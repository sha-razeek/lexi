import AppKit
import Foundation
import ServiceManagement

enum PopupPositionMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case screenCenter = "center"
    case nearCursor = "cursor"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .screenCenter: return "Center of active screen (Spotlight-style)"
        case .nearCursor: return "Near mouse cursor"
        }
    }
}

@MainActor
@Observable
final class AppState {
    let dictionaryManager = DictionaryManager()
    let hotkeyManager = GlobalHotkeyManager()
    let pronunciationService = PronunciationService()
    let collinsService = CollinsDictionaryService()

    // Active Lookup Popup State
    var currentResult: LookupResult?
    var navigationStack: [LookupResult] = []
    var selectedLanguageCode: String?
    var isPopupPinned: Bool = false
    var popupSearchText: String = ""
    var searchFocusTrigger: Int = 0
    var isLoadingCollins: Bool = false

    // Collins API State (only queried when a verified valid key is saved & enabled)
    var collinsApiKey: String = ""
    var collinsKeyStatus: CollinsKeyStatus = .notConfigured
    var collinsDictionaryCode: String {
        didSet { UserDefaults.standard.set(collinsDictionaryCode, forKey: "Lexi.collinsDictionaryCode") }
    }
    var isCollinsEnabled: Bool {
        didSet { UserDefaults.standard.set(isCollinsEnabled, forKey: "Lexi.isCollinsEnabled") }
    }

    var canQueryCollins: Bool {
        isCollinsEnabled
            && collinsKeyStatus.isValid
            && !collinsApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var availableCollinsDictionaries: [CollinsDictionaryMeta] {
        if case .valid(let dicts) = collinsKeyStatus {
            return dicts
        }
        return [CollinsDictionaryMeta(dictionaryCode: "english", dictionaryName: "Collins English Dictionary")]
    }

    // Preferences
    var hotkeyCombo: HotkeyCombo {
        didSet {
            saveHotkeyCombo()
            registerHotkey()
        }
    }

    var popupPositionMode: PopupPositionMode {
        didSet { UserDefaults.standard.set(popupPositionMode.rawValue, forKey: "Lexi.popupPositionMode") }
    }

    var autoPronounce: Bool {
        didSet { UserDefaults.standard.set(autoPronounce, forKey: "Lexi.autoPronounce") }
    }

    var showEtymologyByDefault: Bool {
        didSet { UserDefaults.standard.set(showEtymologyByDefault, forKey: "Lexi.showEtymologyByDefault") }
    }

    var compactMode: Bool {
        didSet { UserDefaults.standard.set(compactMode, forKey: "Lexi.compactMode") }
    }

    var launchAtLogin: Bool {
        didSet { updateLaunchAtLogin() }
    }

    // History & Bookmarks
    var history: [HistoryItem] = []
    var bookmarks: [BookmarkItem] = []

    // Callbacks wired by AppDelegate
    var onToggleQuickLookup: (() -> Void)?
    var onShowPopupAtPoint: ((CGPoint?) -> Void)?
    var onHidePopup: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    private var collinsLookupTask: Task<Void, Never>?

    private let hotkeyKey = "Lexi.hotkeyCombo"
    private let historyKey = "Lexi.history"
    private let bookmarksKey = "Lexi.bookmarks"
    private let collinsKeyDefaultsKey = "Lexi.collinsApiKey"
    private let collinsVerifiedDefaultsKey = "Lexi.collinsKeyVerified"
    private let collinsDictsDefaultsKey = "Lexi.collinsDictionaries"

    init() {
        if let data = UserDefaults.standard.data(forKey: "Lexi.hotkeyCombo"),
           let decoded = try? JSONDecoder().decode(HotkeyCombo.self, from: data) {
            self.hotkeyCombo = decoded
        } else {
            self.hotkeyCombo = .defaultCombo
        }

        if let rawPos = UserDefaults.standard.string(forKey: "Lexi.popupPositionMode"),
           let mode = PopupPositionMode(rawValue: rawPos) {
            self.popupPositionMode = mode
        } else {
            self.popupPositionMode = .screenCenter
        }

        self.collinsDictionaryCode = UserDefaults.standard.string(forKey: "Lexi.collinsDictionaryCode") ?? "english"
        self.isCollinsEnabled = UserDefaults.standard.object(forKey: "Lexi.isCollinsEnabled") as? Bool ?? true
        self.autoPronounce = UserDefaults.standard.bool(forKey: "Lexi.autoPronounce")
        self.showEtymologyByDefault = UserDefaults.standard.bool(forKey: "Lexi.showEtymologyByDefault")
        self.compactMode = UserDefaults.standard.bool(forKey: "Lexi.compactMode")
        self.launchAtLogin = SMAppService.mainApp.status == .enabled

        loadCollinsConfig()
        loadHistoryAndBookmarks()
        registerHotkey()
    }

    func registerHotkey() {
        hotkeyManager.register(combo: hotkeyCombo) { [weak self] in
            self?.handleGlobalHotkeyTriggered()
        }
    }

    // MARK: - Collins API Key Management

    func verifyAndSaveCollinsKey(_ rawKey: String) {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearCollinsKey()
            return
        }

        collinsApiKey = trimmed
        collinsKeyStatus = .verifying
        // Clear verified flag until verification succeeds
        UserDefaults.standard.set(false, forKey: collinsVerifiedDefaultsKey)

        let service = collinsService
        Task { [weak self] in
            do {
                let dicts = try await service.verifyKey(trimmed)
                await MainActor.run {
                    guard let self else { return }
                    self.collinsApiKey = trimmed
                    self.collinsKeyStatus = .valid(dictionaries: dicts)
                    if !dicts.contains(where: { $0.dictionaryCode == self.collinsDictionaryCode }),
                       let first = dicts.first {
                        self.collinsDictionaryCode = first.dictionaryCode
                    }
                    self.saveCollinsConfig(verified: true, dictionaries: dicts)
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    self.collinsKeyStatus = .invalid(message: error.localizedDescription)
                    self.saveCollinsConfig(verified: false, dictionaries: [])
                }
            }
        }
    }

    func clearCollinsKey() {
        collinsLookupTask?.cancel()
        isLoadingCollins = false
        collinsApiKey = ""
        collinsKeyStatus = .notConfigured
        UserDefaults.standard.removeObject(forKey: collinsKeyDefaultsKey)
        UserDefaults.standard.set(false, forKey: collinsVerifiedDefaultsKey)
        UserDefaults.standard.removeObject(forKey: collinsDictsDefaultsKey)
    }

    private func loadCollinsConfig() {
        let savedKey = (UserDefaults.standard.string(forKey: collinsKeyDefaultsKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let verified = UserDefaults.standard.bool(forKey: collinsVerifiedDefaultsKey)
        guard !savedKey.isEmpty, verified else {
            collinsApiKey = ""
            collinsKeyStatus = .notConfigured
            return
        }
        collinsApiKey = savedKey
        if let data = UserDefaults.standard.data(forKey: collinsDictsDefaultsKey),
           let dicts = try? JSONDecoder().decode([CollinsDictionaryMeta].self, from: data),
           !dicts.isEmpty {
            collinsKeyStatus = .valid(dictionaries: dicts)
        } else {
            collinsKeyStatus = .valid(dictionaries: [
                CollinsDictionaryMeta(dictionaryCode: "english", dictionaryName: "Collins English Dictionary")
            ])
        }
    }

    private func saveCollinsConfig(verified: Bool, dictionaries: [CollinsDictionaryMeta]) {
        if verified {
            UserDefaults.standard.set(collinsApiKey, forKey: collinsKeyDefaultsKey)
            UserDefaults.standard.set(true, forKey: collinsVerifiedDefaultsKey)
            if let data = try? JSONEncoder().encode(dictionaries) {
                UserDefaults.standard.set(data, forKey: collinsDictsDefaultsKey)
            }
        } else {
            UserDefaults.standard.removeObject(forKey: collinsKeyDefaultsKey)
            UserDefaults.standard.set(false, forKey: collinsVerifiedDefaultsKey)
            UserDefaults.standard.removeObject(forKey: collinsDictsDefaultsKey)
        }
    }

    // MARK: - Trigger & Lookup Actions

    func handleGlobalHotkeyTriggered() {
        searchFocusTrigger &+= 1
        onToggleQuickLookup?()
    }

    func performLookup(
        word: String,
        preferredLanguageCode: String? = nil,
        pushToStack: Bool = false,
        showPopup: Bool = false,
        anchorPoint: CGPoint? = nil
    ) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        collinsLookupTask?.cancel()
        isLoadingCollins = false

        if pushToStack, let existing = currentResult {
            navigationStack.append(existing)
        } else if !pushToStack {
            navigationStack.removeAll()
        }

        let result = dictionaryManager.lookup(
            rawQuery: trimmed,
            preferredLanguageCode: preferredLanguageCode
        )
        self.currentResult = result
        self.popupSearchText = result.query

        if let preferred = preferredLanguageCode,
           result.groups.contains(where: { $0.languageCode == preferred }) {
            self.selectedLanguageCode = preferred
        } else {
            self.selectedLanguageCode = result.groups.first?.languageCode
        }

        if let firstGroup = result.groups.first {
            recordHistory(
                word: firstGroup.matchedWord,
                languageCode: firstGroup.languageCode,
                gloss: firstGroup.entries.first?.senses.first?.gloss
            )
            if autoPronounce {
                pronunciationService.speak(firstGroup.matchedWord, languageCode: firstGroup.languageCode)
            }
        }

        if showPopup {
            onShowPopupAtPoint?(anchorPoint)
        }

        // Only query Collins API when a verified valid API key is present & enabled
        if canQueryCollins {
            let queryToFetch = result.query
            let dictCode = collinsDictionaryCode
            let apiKey = collinsApiKey
            let service = collinsService
            isLoadingCollins = true

            collinsLookupTask = Task { [weak self] in
                do {
                    let collinsGroup = try await service.lookup(
                        word: queryToFetch,
                        dictionaryCode: dictCode,
                        apiKey: apiKey
                    )
                    try Task.checkCancellation()
                    await MainActor.run {
                        guard let self else { return }
                        self.isLoadingCollins = false
                        guard let current = self.currentResult,
                              current.query.caseInsensitiveCompare(queryToFetch) == .orderedSame else { return }
                        if let collinsGroup {
                            var updatedGroups = current.groups.filter { $0.languageCode != "collins" }
                            updatedGroups.append(collinsGroup)
                            let wasEmpty = current.groups.isEmpty
                            self.currentResult = LookupResult(
                                query: current.query,
                                groups: updatedGroups,
                                suggestions: current.suggestions
                            )
                            if wasEmpty || preferredLanguageCode == "collins" {
                                self.selectedLanguageCode = "collins"
                                self.recordHistory(
                                    word: collinsGroup.matchedWord,
                                    languageCode: "collins",
                                    gloss: collinsGroup.entries.first?.senses.first?.gloss
                                )
                            }
                        }
                    }
                } catch is CancellationError {
                    await MainActor.run {
                        self?.isLoadingCollins = false
                    }
                } catch CollinsDictionaryService.CollinsError.unauthorized {
                    await MainActor.run {
                        guard let self else { return }
                        self.isLoadingCollins = false
                        // Auto-invalidate rejected key so we stop sending Collins requests
                        self.collinsKeyStatus = .invalid(message: "API key was rejected by Collins. Please enter a valid key.")
                        self.saveCollinsConfig(verified: false, dictionaries: [])
                    }
                } catch {
                    await MainActor.run {
                        self?.isLoadingCollins = false
                    }
                }
            }
        }
    }

    func clearCurrentLookup() {
        collinsLookupTask?.cancel()
        isLoadingCollins = false
        navigationStack.removeAll()
        currentResult = nil
        popupSearchText = ""
        selectedLanguageCode = nil
    }

    func navigateBack() {
        collinsLookupTask?.cancel()
        isLoadingCollins = false
        guard let previous = navigationStack.popLast() else { return }
        currentResult = previous
        popupSearchText = previous.query
        selectedLanguageCode = previous.groups.first?.languageCode
    }

    var activeLanguageGroup: LanguageLookupGroup? {
        guard let result = currentResult else { return nil }
        if let code = selectedLanguageCode,
           let match = result.groups.first(where: { $0.languageCode == code }) {
            return match
        }
        return result.groups.first
    }

    func speakCurrentWord() {
        guard let group = activeLanguageGroup else { return }
        let speechLang = group.languageCode == "collins" ? "en" : group.languageCode
        pronunciationService.speak(group.matchedWord, languageCode: speechLang)
    }

    func copyCurrentDefinition() {
        guard let group = activeLanguageGroup else { return }
        var lines: [String] = []
        let ipaPart = group.primaryIPA.map { " \($0)" } ?? ""
        lines.append("\(group.matchedWord)\(ipaPart) [\(group.languageName)]")
        for entry in group.entries.prefix(3) {
            lines.append("• \(entry.displayPOS)")
            for (idx, sense) in entry.senses.prefix(4).enumerated() {
                lines.append("  \(idx + 1). \(sense.gloss)")
            }
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(lines.joined(separator: "\n"), forType: .string)
    }

    // MARK: - Bookmarks & History

    func isBookmarked(word: String, languageCode: String) -> Bool {
        bookmarks.contains {
            $0.word.caseInsensitiveCompare(word) == .orderedSame && $0.languageCode == languageCode
        }
    }

    func toggleBookmarkForCurrent() {
        guard let group = activeLanguageGroup else { return }
        if let idx = bookmarks.firstIndex(where: {
            $0.word.caseInsensitiveCompare(group.matchedWord) == .orderedSame &&
            $0.languageCode == group.languageCode
        }) {
            bookmarks.remove(at: idx)
        } else {
            let gloss = group.entries.first?.senses.first?.gloss ?? ""
            bookmarks.insert(
                BookmarkItem(word: group.matchedWord, languageCode: group.languageCode, primaryGloss: gloss),
                at: 0
            )
        }
        saveHistoryAndBookmarks()
    }

    func removeBookmark(_ item: BookmarkItem) {
        bookmarks.removeAll { $0.id == item.id }
        saveHistoryAndBookmarks()
    }

    func clearHistory() {
        history.removeAll()
        saveHistoryAndBookmarks()
    }

    private func recordHistory(word: String, languageCode: String?, gloss: String?) {
        history.removeAll { $0.word.caseInsensitiveCompare(word) == .orderedSame }
        history.insert(HistoryItem(word: word, primaryLanguageCode: languageCode, primaryGloss: gloss), at: 0)
        if history.count > 60 {
            history = Array(history.prefix(60))
        }
        saveHistoryAndBookmarks()
    }

    private func saveHotkeyCombo() {
        if let data = try? JSONEncoder().encode(hotkeyCombo) {
            UserDefaults.standard.set(data, forKey: hotkeyKey)
        }
    }

    private func loadHistoryAndBookmarks() {
        if let hData = UserDefaults.standard.data(forKey: historyKey),
           let decoded = try? JSONDecoder().decode([HistoryItem].self, from: hData) {
            self.history = decoded
        }
        if let bData = UserDefaults.standard.data(forKey: bookmarksKey),
           let decoded = try? JSONDecoder().decode([BookmarkItem].self, from: bData) {
            self.bookmarks = decoded
        }
    }

    private func saveHistoryAndBookmarks() {
        if let hData = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(hData, forKey: historyKey)
        }
        if let bData = try? JSONEncoder().encode(bookmarks) {
            UserDefaults.standard.set(bData, forKey: bookmarksKey)
        }
    }

    private func updateLaunchAtLogin() {
        do {
            if launchAtLogin {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Silently ignore if running unsigned from dev directory
        }
    }
}
