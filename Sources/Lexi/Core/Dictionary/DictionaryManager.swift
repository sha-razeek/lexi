import Foundation

/// Central manager for all installed offline dictionaries, language priority, and multi-language lookups.
@MainActor
@Observable
final class DictionaryManager {
    private(set) var installedPacks: [InstalledLanguagePack] = []
    private(set) var activeImports: [String: ImportProgress] = [:]
    private(set) var lastImportError: String?

    private var stores: [String: SQLiteDictionaryStore] = [:]
    private let importer = KaikkiImporter()
    private var importTasks: [String: Task<Void, Never>] = [:]

    private let orderDefaultsKey = "Lexi.languageOrder"
    private let disabledDefaultsKey = "Lexi.disabledLanguages"

    var userDictionariesDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("Lexi/Dictionaries", isDirectory: true)
    }

    init() {
        try? FileManager.default.createDirectory(at: userDictionariesDirectory, withIntermediateDirectories: true)
        reloadInstalledDictionaries()
    }

    /// Scans user Application Support directory, app bundle Resources, and local Data/dictionaries directory.
    func reloadInstalledDictionaries() {
        var foundURLsByCode: [String: URL] = [:]

        // Search paths in increasing priority (user directory overrides bundled copies)
        var searchDirs: [URL] = []

        // 1. Development workspace fallback (e.g. ./Data/dictionaries relative to CWD or executable)
        let cwdDataDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Data/dictionaries", isDirectory: true)
        searchDirs.append(cwdDataDir)

        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            // Walk up from .build/release or Lexi.app/Contents/MacOS
            var cursor = execDir
            for _ in 0..<5 {
                let candidate = cursor.appendingPathComponent("Data/dictionaries", isDirectory: true)
                if FileManager.default.fileExists(atPath: candidate.path) {
                    searchDirs.append(candidate)
                    break
                }
                cursor = cursor.deletingLastPathComponent()
            }
        }

        // 2. App Bundle Resources/Dictionaries
        if let resDir = Bundle.main.resourceURL?.appendingPathComponent("Dictionaries", isDirectory: true) {
            searchDirs.append(resDir)
        }

        // 3. User-writable Application Support directory (highest priority)
        searchDirs.append(userDictionariesDirectory)

        for dir in searchDirs {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for file in files where file.pathExtension.lowercased() == "sqlite" {
                let code = file.deletingPathExtension().lastPathComponent.lowercased()
                foundURLsByCode[code] = file
            }
        }

        let disabled = Set(UserDefaults.standard.stringArray(forKey: disabledDefaultsKey) ?? [])
        let savedOrder = UserDefaults.standard.stringArray(forKey: orderDefaultsKey) ?? ["en", "id"]

        var newStores: [String: SQLiteDictionaryStore] = [:]
        var packs: [InstalledLanguagePack] = []

        for (_, url) in foundURLsByCode {
            if let store = SQLiteDictionaryStore(url: url) {
                newStores[store.languageCode] = store
                packs.append(store.makePackInfo(isEnabled: !disabled.contains(store.languageCode)))
            }
        }

        // Sort according to user preference order, then alphabetically
        packs.sort { lhs, rhs in
            let li = savedOrder.firstIndex(of: lhs.code) ?? Int.max
            let ri = savedOrder.firstIndex(of: rhs.code) ?? Int.max
            if li != ri { return li < ri }
            return lhs.displayName < rhs.displayName
        }

        self.stores = newStores
        self.installedPacks = packs
    }

    var enabledPacks: [InstalledLanguagePack] {
        installedPacks.filter(\.isEnabled)
    }

    func setLanguageEnabled(_ code: String, enabled: Bool) {
        var disabled = Set(UserDefaults.standard.stringArray(forKey: disabledDefaultsKey) ?? [])
        if enabled {
            disabled.remove(code)
        } else {
            disabled.insert(code)
        }
        UserDefaults.standard.set(Array(disabled), forKey: disabledDefaultsKey)
        if let idx = installedPacks.firstIndex(where: { $0.code == code }) {
            installedPacks[idx].isEnabled = enabled
        }
    }

    func moveLanguage(code: String, direction: Int) {
        guard let idx = installedPacks.firstIndex(where: { $0.code == code }) else { return }
        let target = idx + direction
        guard installedPacks.indices.contains(target) else { return }
        installedPacks.swapAt(idx, target)
        UserDefaults.standard.set(installedPacks.map(\.code), forKey: orderDefaultsKey)
    }

    func removeLanguage(_ code: String) {
        guard let pack = installedPacks.first(where: { $0.code == code }) else { return }
        stores.removeValue(forKey: code)
        installedPacks.removeAll { $0.code == code }
        // Only delete from user directory so we never destroy developer Data files unexpectedly
        let userFile = userDictionariesDirectory.appendingPathComponent("\(code).sqlite")
        if FileManager.default.fileExists(atPath: userFile.path) {
            try? FileManager.default.removeItem(at: userFile)
        } else if pack.dbURL.path.hasPrefix(userDictionariesDirectory.path) {
            try? FileManager.default.removeItem(at: pack.dbURL)
        }
    }

    func installFromCatalog(_ item: KaikkiCatalogItem) {
        guard importTasks[item.code] == nil else { return }
        lastImportError = nil
        let destDir = userDictionariesDirectory
        let importer = self.importer

        let task = Task { [weak self] in
            do {
                _ = try await importer.downloadAndInstall(item: item, destinationDirectory: destDir) { [weak self] progress in
                    Task { @MainActor in
                        self?.activeImports[item.code] = progress
                    }
                }
                await MainActor.run {
                    self?.activeImports.removeValue(forKey: item.code)
                    self?.importTasks.removeValue(forKey: item.code)
                    self?.reloadInstalledDictionaries()
                }
            } catch is CancellationError {
                await MainActor.run {
                    self?.activeImports.removeValue(forKey: item.code)
                    self?.importTasks.removeValue(forKey: item.code)
                }
            } catch {
                await MainActor.run {
                    self?.activeImports.removeValue(forKey: item.code)
                    self?.importTasks.removeValue(forKey: item.code)
                    self?.lastImportError = "\(item.displayName): \(error.localizedDescription)"
                }
            }
        }
        importTasks[item.code] = task
    }

    func cancelImport(for code: String) {
        importTasks[code]?.cancel()
        importTasks.removeValue(forKey: code)
        activeImports.removeValue(forKey: code)
    }

    func importLocalDictionary(url: URL, code: String, displayName: String, nativeName: String) {
        lastImportError = nil
        let destDir = userDictionariesDirectory
        let importer = self.importer
        let cleanCode = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanCode.isEmpty else { return }

        let task = Task { [weak self] in
            do {
                _ = try await importer.importLocalFile(
                    fileURL: url,
                    langCode: cleanCode,
                    langName: displayName,
                    nativeName: nativeName,
                    destinationDirectory: destDir
                ) { [weak self] progress in
                    Task { @MainActor in
                        self?.activeImports[cleanCode] = progress
                    }
                }
                await MainActor.run {
                    self?.activeImports.removeValue(forKey: cleanCode)
                    self?.importTasks.removeValue(forKey: cleanCode)
                    self?.reloadInstalledDictionaries()
                }
            } catch {
                await MainActor.run {
                    self?.activeImports.removeValue(forKey: cleanCode)
                    self?.importTasks.removeValue(forKey: cleanCode)
                    self?.lastImportError = error.localizedDescription
                }
            }
        }
        importTasks[cleanCode] = task
    }

    // MARK: - Multi-Language Offline Lookup

    func lookup(
        rawQuery: String,
        preferredLanguageCode: String? = nil
    ) -> LookupResult {
        let cleaned = sanitizeQuery(rawQuery)
        guard !cleaned.isEmpty else {
            return LookupResult(query: rawQuery, groups: [], suggestions: [])
        }

        let orderedPacks: [InstalledLanguagePack]
        if let preferred = preferredLanguageCode,
           let idx = enabledPacks.firstIndex(where: { $0.code == preferred }) {
            var list = enabledPacks
            let item = list.remove(at: idx)
            list.insert(item, at: 0)
            orderedPacks = list
        } else {
            orderedPacks = enabledPacks
        }

        var groups: [LanguageLookupGroup] = []

        for pack in orderedPacks {
            guard let store = stores[pack.code] else { continue }
            if let group = lookupInStore(store, pack: pack, query: cleaned) {
                groups.append(group)
            }
        }

        // If nothing found, gather prefix/near suggestions across enabled dictionaries
        var suggestions: [String] = []
        if groups.isEmpty {
            var seen = Set<String>()
            let prefixCandidates = [
                cleaned,
                cleaned.count > 4 ? String(cleaned.prefix(cleaned.count - 1)) : "",
                cleaned.count > 5 ? String(cleaned.prefix(cleaned.count - 2)) : ""
            ].filter { !$0.isEmpty }

            for prefix in prefixCandidates where suggestions.count < 8 {
                for pack in orderedPacks {
                    guard let store = stores[pack.code] else { continue }
                    for s in store.prefixSuggestions(for: prefix, limit: 5) {
                        if seen.insert(s.lowercased()).inserted {
                            suggestions.append(s)
                        }
                        if suggestions.count >= 8 { break }
                    }
                }
            }
        }

        return LookupResult(
            query: cleaned,
            groups: groups,
            suggestions: suggestions
        )
    }

    func autocomplete(prefix: String, languageFilter: String? = nil, limit: Int = 8) -> [String] {
        let cleaned = sanitizeQuery(prefix)
        guard cleaned.count >= 2 else { return [] }
        let targetPacks = enabledPacks.filter { languageFilter == nil || $0.code == languageFilter }
        var seen = Set<String>()
        var out: [String] = []
        for pack in targetPacks {
            guard let store = stores[pack.code] else { continue }
            for word in store.prefixSuggestions(for: cleaned, limit: limit) {
                if seen.insert(word.lowercased()).inserted {
                    out.append(word)
                }
                if out.count >= limit { return out }
            }
        }
        return out
    }

    private func lookupInStore(
        _ store: SQLiteDictionaryStore,
        pack: InstalledLanguagePack,
        query: String
    ) -> LanguageLookupGroup? {
        // 1. Direct exact lookup
        var entries = store.exactEntries(for: query)
        var lemmaNote: LemmaMatch? = nil
        var matchedWord = entries.first?.word ?? query

        // Check if every returned entry is purely a "form-of" inflection redirect
        let isPureFormOf = !entries.isEmpty && entries.allSatisfy { $0.rank >= 40 }

        if entries.isEmpty || isPureFormOf {
            // 2. Look up in indexed forms table (e.g. "running" -> "run", "mengecat" -> "cat")
            let formMatches = store.lemmaMatches(for: query)
            for fm in formMatches {
                let lemmaEntries = store.exactEntries(for: fm.lemma)
                if !lemmaEntries.isEmpty {
                    if entries.isEmpty {
                        entries = lemmaEntries
                        matchedWord = lemmaEntries.first?.word ?? fm.lemma
                        lemmaNote = fm
                    } else {
                        // Show lemma definitions primarily, keeping form note
                        entries = lemmaEntries
                        matchedWord = lemmaEntries.first?.word ?? fm.lemma
                        lemmaNote = fm
                    }
                    break
                }
            }
        }

        // 3. Lightweight morphological fallback for Indonesian & English edge cases
        if entries.isEmpty {
            for (candidate, note) in morphologicalCandidates(for: query, languageCode: pack.code) {
                let candidateEntries = store.exactEntries(for: candidate)
                if !candidateEntries.isEmpty {
                    entries = candidateEntries
                    matchedWord = candidateEntries.first?.word ?? candidate
                    lemmaNote = LemmaMatch(form: query, lemma: matchedWord, tags: note)
                    break
                }
            }
        }

        guard !entries.isEmpty else { return nil }

        return LanguageLookupGroup(
            languageCode: pack.code,
            languageName: pack.displayName,
            nativeName: pack.nativeName,
            badgeText: pack.badgeText,
            accentHex: pack.accentHex,
            matchedWord: matchedWord,
            lemmaNote: lemmaNote,
            entries: entries
        )
    }

    private func sanitizeQuery(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimSet = CharacterSet(charactersIn: ".,;:!?\"'()[]{}<>“”‘’«»—–•…/\\|")
        trimmed = trimmed.trimmingCharacters(in: trimSet)
        // Strip English possessive 's or ’s
        if trimmed.lowercased().hasSuffix("'s") || trimmed.lowercased().hasSuffix("’s") {
            trimmed = String(trimmed.dropLast(2))
        }
        return trimmed
    }

    private func morphologicalCandidates(for word: String, languageCode: String) -> [(String, String)] {
        let lower = word.lowercased()
        var candidates: [(String, String)] = []

        if languageCode == "id" || languageCode == "ms" {
            // Common Indonesian clitics & suffixes (-nya, -ku, -mu, -lah, -kah, -kan, -an, -i)
            for suffix in ["nya", "lah", "kah", "ku", "mu", "kan", "an"] {
                if lower.hasSuffix(suffix) && lower.count > suffix.count + 2 {
                    candidates.append((String(lower.dropLast(suffix.count)), "suffix -\(suffix)"))
                }
            }
            // Reduplication (e.g. "buku-buku" -> "buku")
            let parts = lower.split(separator: "-")
            if parts.count == 2 && parts[0] == parts[1] {
                candidates.append((String(parts[0]), "plural reduplication"))
            }
            // Common Indonesian prefixes (ber-, ter-, di-, ke-, se-, pe-, me-, mem-, men-, meng-, meny-)
            for prefix in ["meng", "meny", "mem", "men", "ber", "ter", "per", "di", "ke", "se", "me", "pe"] {
                if lower.hasPrefix(prefix) && lower.count > prefix.count + 2 {
                    let stem = String(lower.dropFirst(prefix.count))
                    candidates.append((stem, "prefix \(prefix)-"))
                    if prefix == "meny" { candidates.append(("s" + stem, "prefix meny-")) }
                    if prefix == "mem" { candidates.append(("p" + stem, "prefix mem-")) }
                    if prefix == "men" { candidates.append(("t" + stem, "prefix men-")) }
                    if prefix == "meng" { candidates.append(("k" + stem, "prefix meng-")) }
                }
            }
        } else if languageCode == "en" {
            if lower.hasSuffix("ies") && lower.count > 4 {
                candidates.append((String(lower.dropLast(3)) + "y", "plural/3rd person"))
            }
            if lower.hasSuffix("es") && lower.count > 4 {
                candidates.append((String(lower.dropLast(2)), "plural/3rd person"))
            }
            if lower.hasSuffix("s") && lower.count > 3 && !lower.hasSuffix("ss") {
                candidates.append((String(lower.dropLast()), "plural/3rd person"))
            }
            if lower.hasSuffix("ed") && lower.count > 4 {
                candidates.append((String(lower.dropLast(2)), "past tense"))
                candidates.append((String(lower.dropLast(1)), "past tense"))
            }
            if lower.hasSuffix("ing") && lower.count > 5 {
                candidates.append((String(lower.dropLast(3)), "gerund/participle"))
                candidates.append((String(lower.dropLast(3)) + "e", "gerund/participle"))
            }
        }

        return candidates
    }
}
