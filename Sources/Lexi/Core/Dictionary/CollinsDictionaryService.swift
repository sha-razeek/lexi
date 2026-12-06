import Foundation

struct CollinsDictionaryMeta: Identifiable, Codable, Hashable, Sendable {
    let dictionaryCode: String
    let dictionaryName: String

    var id: String { dictionaryCode }
}

enum CollinsKeyStatus: Equatable, Sendable {
    case notConfigured
    case verifying
    case valid(dictionaries: [CollinsDictionaryMeta])
    case invalid(message: String)

    var isValid: Bool {
        if case .valid = self { return true }
        return false
    }
}

/// Optional online lookup client for the Collins Dictionary REST API v1.
/// Only invoked when the user has supplied and verified their own API key.
actor CollinsDictionaryService {
    enum CollinsError: LocalizedError, Sendable {
        case emptyKey
        case unauthorized
        case invalidResponse(Int)
        case networkError(String)

        var errorDescription: String? {
            switch self {
            case .emptyKey: return "Enter a Collins API key first."
            case .unauthorized: return "Invalid or unauthorized Collins API key."
            case .invalidResponse(let code): return "Collins API returned HTTP \(code)."
            case .networkError(let msg): return msg
            }
        }
    }

    private let baseURL = "https://api.collinsdictionary.com/api/v1"
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: config)
    }

    /// Verifies the user-supplied API key by calling GET /dictionaries and returning the accessible dictionaries.
    func verifyKey(_ rawKey: String) async throws -> [CollinsDictionaryMeta] {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw CollinsError.emptyKey }

        guard let url = URL(string: "\(baseURL)/dictionaries") else {
            throw CollinsError.networkError("Invalid endpoint URL.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(key, forHTTPHeaderField: "accessKey")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw CollinsError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw CollinsError.networkError("Unexpected response from Collins API.")
        }

        if http.statusCode == 401 || http.statusCode == 403 {
            throw CollinsError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            throw CollinsError.invalidResponse(http.statusCode)
        }

        struct RawDict: Decodable {
            let dictionaryCode: String
            let dictionaryName: String?
        }

        if let decoded = try? JSONDecoder().decode([RawDict].self, from: data), !decoded.isEmpty {
            return decoded.map {
                CollinsDictionaryMeta(
                    dictionaryCode: $0.dictionaryCode,
                    dictionaryName: $0.dictionaryName ?? $0.dictionaryCode.capitalized
                )
            }
        }

        // Fallback default if API returns non-empty 200 payload with unexpected wrapper
        return [CollinsDictionaryMeta(dictionaryCode: "english", dictionaryName: "Collins English Dictionary")]
    }

    /// Looks up a word in the chosen Collins dictionary using the verified user key.
    func lookup(word: String, dictionaryCode: String, apiKey: String) async throws -> LanguageLookupGroup? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !query.isEmpty else { return nil }

        var components = URLComponents(string: "\(baseURL)/dictionaries/\(dictionaryCode)/search/first")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "xml")
        ]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(key, forHTTPHeaderField: "accessKey")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw CollinsError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw CollinsError.unauthorized
        }
        if http.statusCode == 404 {
            return nil
        }
        guard (200..<300).contains(http.statusCode) else {
            throw CollinsError.invalidResponse(http.statusCode)
        }

        struct FirstMatchResponse: Decodable {
            let entryLabel: String?
            let entryContent: String?
            let dictionaryCode: String?
        }

        guard let decoded = try? JSONDecoder().decode(FirstMatchResponse.self, from: data),
              let content = decoded.entryContent, !content.isEmpty else {
            return nil
        }

        let headword = decoded.entryLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? decoded.entryLabel!
            : query

        let entries = CollinsEntryContentParser.parse(content: content, headword: headword)
        guard !entries.isEmpty else { return nil }

        return LanguageLookupGroup(
            languageCode: "collins",
            languageName: "Collins",
            nativeName: "Collins Dictionary",
            badgeText: "COL",
            accentHex: "#EC4899",
            matchedWord: headword,
            lemmaNote: nil,
            entries: entries,
            isOnline: true,
            sourceLabel: "Online • Collins"
        )
    }
}

// MARK: - Collins XML / HTML Entry Content Parser

private enum CollinsEntryContentParser {
    static func parse(content: String, headword: String) -> [DictionaryEntry] {
        // Attempt structured XML parsing first (format=xml)
        let xmlDelegate = CollinsXMLParserDelegate(headword: headword)
        if let data = content.data(using: .utf8) {
            let parser = XMLParser(data: data)
            parser.delegate = xmlDelegate
            if parser.parse(), !xmlDelegate.builtEntries.isEmpty {
                return xmlDelegate.builtEntries
            }
        }

        // Fallback: strip HTML/XML tags cleanly so definitions still display nicely even if Collins returns HTML
        let plain = stripTags(content)
        guard !plain.isEmpty else { return [] }
        let chunks = plain
            .components(separatedBy: CharacterSet.newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count > 2 }
        let senses = chunks.prefix(8).map {
            WordSense(gloss: $0, tags: nil, examples: nil, synonyms: nil, antonyms: nil, formOf: nil)
        }
        guard !senses.isEmpty else { return [] }
        return [
            DictionaryEntry(
                id: 900_001,
                word: headword,
                languageCode: "collins",
                pos: "entry",
                rank: 1,
                ipas: [],
                etymology: nil,
                senses: senses,
                synonyms: [],
                antonyms: []
            )
        ]
    }

    private static func stripTags(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "<[^>]+>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private final class CollinsXMLParserDelegate: NSObject, XMLParserDelegate {
    private let headword: String
    private var elementStack: [String] = []
    private var currentText = ""

    private var currentPOS: String = ""
    private var currentIPAs: [IPAItem] = []
    private var currentSenses: [WordSense] = []
    private var currentSenseGloss: String = ""
    private var currentSenseExamples: [WordExample] = []
    private var currentSenseTags: [String] = []
    private var currentEtymology: String = ""
    private var currentSynonyms: [String] = []

    private var inSense = false
    private var inExample = false
    private var inDef = false
    private var inPOS = false
    private var inPron = false
    private var inEtym = false
    private var inLabel = false
    private var inSynonym = false

    private(set) var builtEntries: [DictionaryEntry] = []
    private var nextID: Int64 = 900_000

    init(headword: String) {
        self.headword = headword
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.lowercased()
        elementStack.append(tag)
        currentText = ""

        switch tag {
        case "hom":
            flushEntryIfNeeded()
        case "sense":
            inSense = true
            currentSenseGloss = ""
            currentSenseExamples = []
            currentSenseTags = []
        case "def":
            inDef = true
        case "pos":
            inPOS = true
        case "pron":
            inPron = true
        case "cit":
            if attributeDict["type"]?.lowercased() == "example" || attributeDict["type"] == nil {
                inExample = true
            }
        case "etym":
            inEtym = true
        case "lbl":
            inLabel = true
        case "xr":
            if attributeDict["type"]?.lowercased() == "syn" {
                inSynonym = true
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = elementName.lowercased()
        let cleaned = currentText
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        switch tag {
        case "pos":
            if !cleaned.isEmpty {
                if !currentSenses.isEmpty && !currentPOS.isEmpty && currentPOS.lowercased() != cleaned.lowercased() {
                    flushEntryIfNeeded()
                }
                currentPOS = cleaned
            }
            inPOS = false

        case "pron":
            if !cleaned.isEmpty, !currentIPAs.contains(where: { $0.ipa == cleaned }) {
                let formatted = cleaned.hasPrefix("/") ? cleaned : "/\(cleaned)/"
                currentIPAs.append(IPAItem(ipa: formatted, tags: nil))
            }
            inPron = false

        case "def":
            if !cleaned.isEmpty {
                if currentSenseGloss.isEmpty {
                    currentSenseGloss = cleaned
                } else {
                    currentSenseGloss += "; \(cleaned)"
                }
            }
            inDef = false

        case "quote":
            if inExample && !cleaned.isEmpty && currentSenseExamples.count < 2 {
                currentSenseExamples.append(WordExample(text: cleaned, translation: nil))
            }

        case "cit":
            inExample = false

        case "lbl":
            if inSense && !cleaned.isEmpty && cleaned.count <= 24 && currentSenseTags.count < 3 {
                currentSenseTags.append(cleaned)
            }
            inLabel = false

        case "ref":
            if inSynonym && !cleaned.isEmpty && !currentSynonyms.contains(cleaned) && currentSynonyms.count < 8 {
                currentSynonyms.append(cleaned)
            }

        case "xr":
            inSynonym = false

        case "etym":
            if !cleaned.isEmpty && currentEtymology.isEmpty {
                currentEtymology = String(cleaned.prefix(400))
            }
            inEtym = false

        case "sense":
            if !currentSenseGloss.isEmpty {
                currentSenses.append(WordSense(
                    gloss: currentSenseGloss,
                    tags: currentSenseTags.isEmpty ? nil : currentSenseTags,
                    examples: currentSenseExamples.isEmpty ? nil : currentSenseExamples,
                    synonyms: nil,
                    antonyms: nil,
                    formOf: nil
                ))
            }
            inSense = false
            currentSenseGloss = ""
            currentSenseExamples = []
            currentSenseTags = []

        case "hom", "entry":
            flushEntryIfNeeded()

        default:
            break
        }

        if !elementStack.isEmpty { elementStack.removeLast() }
        currentText = ""
    }

    private func flushEntryIfNeeded() {
        guard !currentSenses.isEmpty else { return }
        nextID += 1
        builtEntries.append(DictionaryEntry(
            id: nextID,
            word: headword,
            languageCode: "collins",
            pos: currentPOS.isEmpty ? "entry" : currentPOS,
            rank: Int(nextID - 900_000),
            ipas: currentIPAs,
            etymology: currentEtymology.isEmpty ? nil : currentEtymology,
            senses: currentSenses,
            synonyms: currentSynonyms,
            antonyms: []
        ))
        currentPOS = ""
        currentSenses = []
        currentSynonyms = []
    }
}
