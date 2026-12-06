import Foundation

// MARK: - Language Catalog & Pack Models

struct KaikkiCatalogItem: Identifiable, Hashable, Sendable, Codable {
    let code: String
    let displayName: String
    let nativeName: String
    let badgeText: String
    let estimatedSizeLabel: String
    let downloadURL: String
    let accentHex: String

    var id: String { code }

    static let curatedCatalog: [KaikkiCatalogItem] = [
        KaikkiCatalogItem(
            code: "en",
            displayName: "English",
            nativeName: "English",
            badgeText: "EN",
            estimatedSizeLabel: "~535 MB download",
            downloadURL: "https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl.gz",
            accentHex: "#3B82F6"
        ),
        KaikkiCatalogItem(
            code: "id",
            displayName: "Indonesian",
            nativeName: "Bahasa Indonesia",
            badgeText: "ID",
            estimatedSizeLabel: "~11 MB download",
            downloadURL: "https://kaikki.org/dictionary/Indonesian/kaikki.org-dictionary-Indonesian.jsonl.gz",
            accentHex: "#EF4444"
        ),
        KaikkiCatalogItem(
            code: "ms",
            displayName: "Malay",
            nativeName: "Bahasa Melayu",
            badgeText: "MS",
            estimatedSizeLabel: "~9 MB download",
            downloadURL: "https://kaikki.org/dictionary/Malay/kaikki.org-dictionary-Malay.jsonl.gz",
            accentHex: "#10B981"
        ),
        KaikkiCatalogItem(
            code: "es",
            displayName: "Spanish",
            nativeName: "Español",
            badgeText: "ES",
            estimatedSizeLabel: "~165 MB download",
            downloadURL: "https://kaikki.org/dictionary/Spanish/kaikki.org-dictionary-Spanish.jsonl.gz",
            accentHex: "#F59E0B"
        ),
        KaikkiCatalogItem(
            code: "fr",
            displayName: "French",
            nativeName: "Français",
            badgeText: "FR",
            estimatedSizeLabel: "~170 MB download",
            downloadURL: "https://kaikki.org/dictionary/French/kaikki.org-dictionary-French.jsonl.gz",
            accentHex: "#6366F1"
        ),
        KaikkiCatalogItem(
            code: "de",
            displayName: "German",
            nativeName: "Deutsch",
            badgeText: "DE",
            estimatedSizeLabel: "~130 MB download",
            downloadURL: "https://kaikki.org/dictionary/German/kaikki.org-dictionary-German.jsonl.gz",
            accentHex: "#EAB308"
        ),
        KaikkiCatalogItem(
            code: "ja",
            displayName: "Japanese",
            nativeName: "日本語",
            badgeText: "JA",
            estimatedSizeLabel: "~85 MB download",
            downloadURL: "https://kaikki.org/dictionary/Japanese/kaikki.org-dictionary-Japanese.jsonl.gz",
            accentHex: "#EC4899"
        ),
        KaikkiCatalogItem(
            code: "ko",
            displayName: "Korean",
            nativeName: "한국어",
            badgeText: "KO",
            estimatedSizeLabel: "~30 MB download",
            downloadURL: "https://kaikki.org/dictionary/Korean/kaikki.org-dictionary-Korean.jsonl.gz",
            accentHex: "#8B5CF6"
        ),
        KaikkiCatalogItem(
            code: "zh",
            displayName: "Chinese",
            nativeName: "中文",
            badgeText: "ZH",
            estimatedSizeLabel: "~125 MB download",
            downloadURL: "https://kaikki.org/dictionary/Chinese/kaikki.org-dictionary-Chinese.jsonl.gz",
            accentHex: "#F43F5E"
        ),
        KaikkiCatalogItem(
            code: "nl",
            displayName: "Dutch",
            nativeName: "Nederlands",
            badgeText: "NL",
            estimatedSizeLabel: "~45 MB download",
            downloadURL: "https://kaikki.org/dictionary/Dutch/kaikki.org-dictionary-Dutch.jsonl.gz",
            accentHex: "#F97316"
        ),
        KaikkiCatalogItem(
            code: "it",
            displayName: "Italian",
            nativeName: "Italiano",
            badgeText: "IT",
            estimatedSizeLabel: "~120 MB download",
            downloadURL: "https://kaikki.org/dictionary/Italian/kaikki.org-dictionary-Italian.jsonl.gz",
            accentHex: "#22C55E"
        ),
        KaikkiCatalogItem(
            code: "pt",
            displayName: "Portuguese",
            nativeName: "Português",
            badgeText: "PT",
            estimatedSizeLabel: "~95 MB download",
            downloadURL: "https://kaikki.org/dictionary/Portuguese/kaikki.org-dictionary-Portuguese.jsonl.gz",
            accentHex: "#14B8A6"
        ),
        KaikkiCatalogItem(
            code: "ar",
            displayName: "Arabic",
            nativeName: "العربية",
            badgeText: "AR",
            estimatedSizeLabel: "~40 MB download",
            downloadURL: "https://kaikki.org/dictionary/Arabic/kaikki.org-dictionary-Arabic.jsonl.gz",
            accentHex: "#06B6D4"
        ),
        KaikkiCatalogItem(
            code: "hi",
            displayName: "Hindi",
            nativeName: "हिन्दी",
            badgeText: "HI",
            estimatedSizeLabel: "~12 MB download",
            downloadURL: "https://kaikki.org/dictionary/Hindi/kaikki.org-dictionary-Hindi.jsonl.gz",
            accentHex: "#FB923C"
        ),
        KaikkiCatalogItem(
            code: "ru",
            displayName: "Russian",
            nativeName: "Русский",
            badgeText: "RU",
            estimatedSizeLabel: "~110 MB download",
            downloadURL: "https://kaikki.org/dictionary/Russian/kaikki.org-dictionary-Russian.jsonl.gz",
            accentHex: "#0EA5E9"
        )
    ]

    static func item(for code: String) -> KaikkiCatalogItem? {
        curatedCatalog.first { $0.code.caseInsensitiveCompare(code) == .orderedSame }
    }
}

struct InstalledLanguagePack: Identifiable, Hashable, Sendable {
    let code: String
    let displayName: String
    let nativeName: String
    let badgeText: String
    let accentHex: String
    let wordCount: Int
    let entryCount: Int
    let formCount: Int
    let fileSizeBytes: Int64
    let dbURL: URL
    let builtAt: String
    var isEnabled: Bool

    var id: String { code }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var speechLocaleIdentifier: String {
        switch code.lowercased() {
        case "en": return "en-US"
        case "id": return "id-ID"
        case "ms": return "ms-MY"
        case "es": return "es-ES"
        case "fr": return "fr-FR"
        case "de": return "de-DE"
        case "ja": return "ja-JP"
        case "ko": return "ko-KR"
        case "zh": return "zh-CN"
        case "nl": return "nl-NL"
        case "it": return "it-IT"
        case "pt": return "pt-PT"
        case "ar": return "ar-SA"
        case "hi": return "hi-IN"
        case "ru": return "ru-RU"
        default: return code
        }
    }
}

// MARK: - Dictionary Entry Models

struct EntryPayload: Codable, Sendable {
    let senses: [WordSense]
    let ipas: [IPAItem]?
    let etymology: String?
    let synonyms: [String]?
    let antonyms: [String]?
}

struct IPAItem: Codable, Hashable, Sendable, Identifiable {
    let ipa: String
    let tags: [String]?

    var id: String { ipa + (tags?.joined() ?? "") }
}

struct WordExample: Codable, Hashable, Sendable, Identifiable {
    let text: String
    let translation: String?

    var id: String { text }
}

struct WordSense: Codable, Hashable, Sendable, Identifiable {
    let gloss: String
    let tags: [String]?
    let examples: [WordExample]?
    let synonyms: [String]?
    let antonyms: [String]?
    let formOf: [String]?

    var id: String { gloss + (tags?.joined() ?? "") }
}

struct DictionaryEntry: Identifiable, Hashable, Sendable {
    let id: Int64
    let word: String
    let languageCode: String
    let pos: String
    let rank: Int
    let ipas: [IPAItem]
    let etymology: String?
    let senses: [WordSense]
    let synonyms: [String]
    let antonyms: [String]

    var displayPOS: String {
        switch pos.lowercased() {
        case "noun": return "Noun"
        case "verb": return "Verb"
        case "adj": return "Adjective"
        case "adv": return "Adverb"
        case "pron": return "Pronoun"
        case "prep": return "Preposition"
        case "conj": return "Conjunction"
        case "det": return "Determiner"
        case "art": return "Article"
        case "intj": return "Interjection"
        case "num": return "Numeral"
        case "phrase": return "Phrase"
        case "proverb": return "Proverb"
        case "name": return "Proper Noun"
        case "abbrev": return "Abbreviation"
        case "contraction": return "Contraction"
        case "prefix": return "Prefix"
        case "suffix": return "Suffix"
        case "affix": return "Affix"
        case "infix": return "Infix"
        case "character": return "Character"
        case "symbol": return "Symbol"
        default: return pos.capitalized
        }
    }
}

struct LemmaMatch: Hashable, Sendable {
    let form: String
    let lemma: String
    let tags: String?
}

struct LanguageLookupGroup: Identifiable, Hashable, Sendable {
    let languageCode: String
    let languageName: String
    let nativeName: String
    let badgeText: String
    let accentHex: String
    let matchedWord: String
    let lemmaNote: LemmaMatch?
    let entries: [DictionaryEntry]
    var isOnline: Bool = false
    var sourceLabel: String = "Offline • Kaikki"

    var id: String { languageCode }

    var primaryIPA: String? {
        for entry in entries {
            if let first = entry.ipas.first?.ipa, !first.isEmpty {
                return first
            }
        }
        return nil
    }

    var allSynonyms: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in entries {
            for s in entry.synonyms {
                if seen.insert(s.lowercased()).inserted { result.append(s) }
            }
            for sense in entry.senses {
                for s in (sense.synonyms ?? []) {
                    if seen.insert(s.lowercased()).inserted { result.append(s) }
                }
            }
        }
        return Array(result.prefix(10))
    }

    var allAntonyms: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in entries {
            for a in entry.antonyms {
                if seen.insert(a.lowercased()).inserted { result.append(a) }
            }
            for sense in entry.senses {
                for a in (sense.antonyms ?? []) {
                    if seen.insert(a.lowercased()).inserted { result.append(a) }
                }
            }
        }
        return Array(result.prefix(6))
    }

    var firstEtymology: String? {
        entries.compactMap(\.etymology).first { !$0.isEmpty }
    }
}

struct LookupResult: Sendable {
    let query: String
    let groups: [LanguageLookupGroup]
    let suggestions: [String]

    var isEmpty: Bool { groups.isEmpty }
}

struct HistoryItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let word: String
    let primaryLanguageCode: String?
    let primaryGloss: String?
    let timestamp: Date

    init(word: String, primaryLanguageCode: String?, primaryGloss: String?, timestamp: Date = Date()) {
        self.id = UUID()
        self.word = word
        self.primaryLanguageCode = primaryLanguageCode
        self.primaryGloss = primaryGloss
        self.timestamp = timestamp
    }
}

struct BookmarkItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let word: String
    let languageCode: String
    let primaryGloss: String
    let savedAt: Date

    init(word: String, languageCode: String, primaryGloss: String, savedAt: Date = Date()) {
        self.id = UUID()
        self.word = word
        self.languageCode = languageCode
        self.primaryGloss = primaryGloss
        self.savedAt = savedAt
    }
}
