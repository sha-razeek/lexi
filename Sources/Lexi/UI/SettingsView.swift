import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var appState: AppState
    @State private var selectedSection: SettingsSection = .languages
    @State private var catalogSearch = ""
    @State private var showImportSheet = false
    @State private var importLangCode = ""
    @State private var importLangName = ""
    @State private var importNativeName = ""
    @State private var selectedImportFile: URL?
    @State private var collinsKeyDraft = ""
    @State private var revealCollinsKey = false

    enum SettingsSection: String, CaseIterable, Identifiable {
        case general = "General"
        case languages = "Languages"
        case onlineAPIs = "Online APIs"
        case bookmarks = "Bookmarks"

        var id: String { rawValue }
        var icon: String {
            switch self {
            case .general: return "gearshape.fill"
            case .languages: return "globe"
            case .onlineAPIs: return "cloud.fill"
            case .bookmarks: return "bookmark.fill"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $selectedSection) { section in
                Label(section.rawValue, systemImage: section.icon)
                    .tag(section)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(175)
        } detail: {
            Group {
                switch selectedSection {
                case .general:
                    generalTab
                case .languages:
                    languagesTab
                case .onlineAPIs:
                    onlineAPIsTab
                case .bookmarks:
                    bookmarksTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 680, minHeight: 500)
        .onAppear {
            collinsKeyDraft = appState.collinsApiKey
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("General & Shortcut")
                    .font(.system(size: 20, weight: .bold))

                // Shortcut Card
                VStack(alignment: .leading, spacing: 12) {
                    Text("Quick Lookup Shortcut")
                        .font(.system(size: 13, weight: .semibold))
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Press anywhere to open the dictionary popup and type immediately:")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Text("Works system-wide with zero macOS permissions required.")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        HotkeyRecorderView(combo: $appState.hotkeyCombo)
                    }
                }
                .padding(14)
                .adaptiveGlassCard()

                // Popup Position Card
                VStack(alignment: .leading, spacing: 10) {
                    Text("Popup Position")
                        .font(.system(size: 13, weight: .semibold))
                    Picker("Open popup at", selection: $appState.popupPositionMode) {
                        ForEach(PopupPositionMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .font(.system(size: 12.5))
                }
                .padding(14)
                .adaptiveGlassCard()

                // Appearance & Behavior Card
                VStack(alignment: .leading, spacing: 10) {
                    Text("Popup Behavior")
                        .font(.system(size: 13, weight: .semibold))

                    Toggle("Compact popup layout (hide examples)", isOn: $appState.compactMode)
                    Toggle("Expand etymology by default", isOn: $appState.showEtymologyByDefault)
                    Toggle("Auto-pronounce looked up words", isOn: $appState.autoPronounce)
                    Toggle("Launch Lexi at login", isOn: $appState.launchAtLogin)
                }
                .font(.system(size: 12.5))
                .padding(14)
                .adaptiveGlassCard()
            }
            .padding(22)
        }
    }

    // MARK: - Languages Tab

    private var languagesTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Offline Dictionaries")
                            .font(.system(size: 20, weight: .bold))
                        Text("Powered by Kaikki.org Wiktionary dumps — 100% offline SQLite lookups.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        openLocalDictionaryPicker()
                    } label: {
                        Label("Import File…", systemImage: "square.and.arrow.down")
                    }
                    .controlSize(.small)
                }

                if let err = appState.dictionaryManager.lastImportError {
                    HStack(spacing: 8) {
                        Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                        Text(err).font(.system(size: 12))
                        Spacer()
                    }
                    .padding(10)
                    .adaptiveGlassCard(cornerRadius: 10, tint: .red)
                }

                // Installed Languages
                VStack(alignment: .leading, spacing: 8) {
                    Text("INSTALLED (LOOKUP PRIORITY ORDER)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)

                    if appState.dictionaryManager.installedPacks.isEmpty {
                        Text("No offline dictionaries installed yet. Download English or Indonesian below.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .adaptiveGlassCard()
                    } else {
                        VStack(spacing: 8) {
                            ForEach(Array(appState.dictionaryManager.installedPacks.enumerated()), id: \.element.id) { idx, pack in
                                installedPackRow(pack: pack, index: idx, total: appState.dictionaryManager.installedPacks.count)
                            }
                        }
                    }
                }

                // Expandable Kaikki.org Catalog
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("ADD MORE LANGUAGES FROM KAIKKI.ORG")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                        Spacer()
                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            TextField("Filter languages…", text: $catalogSearch)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .frame(width: 140)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .adaptiveGlassCard(cornerRadius: 8)
                    }

                    let installedCodes = Set(appState.dictionaryManager.installedPacks.map(\.code))
                    let available = KaikkiCatalogItem.curatedCatalog.filter { item in
                        !installedCodes.contains(item.code) && (
                            catalogSearch.isEmpty ||
                            item.displayName.localizedCaseInsensitiveContains(catalogSearch) ||
                            item.nativeName.localizedCaseInsensitiveContains(catalogSearch) ||
                            item.code.localizedCaseInsensitiveContains(catalogSearch)
                        )
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(available) { item in
                            catalogItemCard(item)
                        }
                    }
                }
            }
            .padding(22)
        }
        .sheet(isPresented: $showImportSheet) {
            importMetadataSheet
        }
    }

    private func installedPackRow(pack: InstalledLanguagePack, index: Int, total: Int) -> some View {
        HStack(spacing: 12) {
            Text(pack.badgeText)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color(hex: pack.accentHex).gradient)
                )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(pack.displayName)
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(pack.nativeName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Text("\(pack.wordCount.formatted()) words • \(pack.entryCount.formatted()) entries • \(pack.formattedSize)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    appState.dictionaryManager.moveLanguage(code: pack.code, direction: -1)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)

                Button {
                    appState.dictionaryManager.moveLanguage(code: pack.code, direction: 1)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.borderless)
                .disabled(index == total - 1)
            }

            Toggle("", isOn: Binding(
                get: { pack.isEnabled },
                set: { appState.dictionaryManager.setLanguageEnabled(pack.code, enabled: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)

            Button(role: .destructive) {
                appState.dictionaryManager.removeLanguage(pack.code)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Remove offline dictionary")
        }
        .padding(12)
        .adaptiveGlassCard(cornerRadius: 12)
    }

    private func catalogItemCard(_ item: KaikkiCatalogItem) -> some View {
        let progress = appState.dictionaryManager.activeImports[item.code]

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(item.badgeText)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(hex: item.accentHex))
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(hex: item.accentHex).opacity(0.16))
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.displayName)
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(item.nativeName) • \(item.estimatedSizeLabel)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }

            if let progress {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress.fractionCompleted)
                        .controlSize(.small)
                    HStack {
                        Text("\(progress.stage.rawValue): \(progress.detail)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Button("Cancel") {
                            appState.dictionaryManager.cancelImport(for: item.code)
                        }
                        .font(.system(size: 10))
                        .buttonStyle(.borderless)
                    }
                }
            } else {
                HStack {
                    Spacer()
                    Button {
                        appState.dictionaryManager.installFromCatalog(item)
                    } label: {
                        Label("Download", systemImage: "arrow.down.circle")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .padding(11)
        .adaptiveGlassCard(cornerRadius: 12)
    }

    private func openLocalDictionaryPicker() {
        let panel = NSOpenPanel()
        panel.title = "Import Kaikki Dictionary (.jsonl, .jsonl.gz, or .sqlite)"
        panel.allowedContentTypes = [
            UTType(filenameExtension: "gz") ?? .data,
            UTType(filenameExtension: "jsonl") ?? .plainText,
            UTType(filenameExtension: "sqlite") ?? .database
        ]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            selectedImportFile = url
            importLangCode = ""
            importLangName = ""
            importNativeName = ""
            showImportSheet = true
        }
    }

    private var importMetadataSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import Offline Dictionary")
                .font(.headline)
            if let file = selectedImportFile {
                Text(file.lastPathComponent)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextField("Language Code (e.g. es, ja, nl)", text: $importLangCode)
            TextField("Display Name (e.g. Spanish)", text: $importLangName)
            TextField("Native Name (e.g. Español)", text: $importNativeName)
            HStack {
                Spacer()
                Button("Cancel") { showImportSheet = false }
                Button("Import") {
                    if let file = selectedImportFile {
                        appState.dictionaryManager.importLocalDictionary(
                            url: file,
                            code: importLangCode,
                            displayName: importLangName.isEmpty ? importLangCode.uppercased() : importLangName,
                            nativeName: importNativeName.isEmpty ? importLangName : importNativeName
                        )
                    }
                    showImportSheet = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(importLangCode.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 340)
    }

    // MARK: - Online APIs Tab (Collins Dictionary)

    private var onlineAPIsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Online Dictionary APIs")
                        .font(.system(size: 20, weight: .bold))
                    Text("Optionally enrich offline Kaikki lookups with your own third-party API keys.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                // Collins Dictionary API Card
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Text("COL")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color(hex: "#EC4899").gradient)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Collins Dictionary API")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Bring your own API key from api.collinsdictionary.com")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        collinsStatusBadge
                    }

                    Divider().opacity(0.16)

                    // API Key input row
                    VStack(alignment: .leading, spacing: 6) {
                        Text("API Access Key")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            Group {
                                if revealCollinsKey {
                                    TextField("Paste your Collins API key…", text: $collinsKeyDraft)
                                } else {
                                    SecureField("Paste your Collins API key…", text: $collinsKeyDraft)
                                }
                            }
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5, design: .monospaced))
                            .onSubmit {
                                appState.verifyAndSaveCollinsKey(collinsKeyDraft)
                            }

                            Button {
                                revealCollinsKey.toggle()
                            } label: {
                                Image(systemName: revealCollinsKey ? "eye.slash" : "eye")
                                    .font(.system(size: 12))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(revealCollinsKey ? "Hide key" : "Show key")

                            Button("Verify & Save") {
                                appState.verifyAndSaveCollinsKey(collinsKeyDraft)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(
                                collinsKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                appState.collinsKeyStatus == .verifying
                            )
                        }
                    }

                    // Validation feedback message
                    switch appState.collinsKeyStatus {
                    case .notConfigured:
                        Text("No Collins API key configured. Lexi will stay 100% offline until a valid key is verified.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    case .verifying:
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Verifying key with api.collinsdictionary.com…")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    case .valid(let dicts):
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Text("Key verified — \(dicts.count) Collins \(dicts.count == 1 ? "dictionary" : "dictionaries") available.")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.green)
                            }

                            Toggle("Query Collins alongside offline dictionaries", isOn: $appState.isCollinsEnabled)
                                .font(.system(size: 12.5))

                            HStack {
                                Text("Dictionary")
                                    .font(.system(size: 12.5))
                                Spacer()
                                Picker("", selection: $appState.collinsDictionaryCode) {
                                    ForEach(dicts) { dict in
                                        Text(dict.dictionaryName).tag(dict.dictionaryCode)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 260)
                            }
                        }
                    case .invalid(let message):
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "xmark.octagon.fill")
                                .foregroundStyle(.red)
                            Text("\(message) Collins lookups are disabled until a valid key is saved.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.red)
                        }
                    }

                    if !appState.collinsApiKey.isEmpty || appState.collinsKeyStatus != .notConfigured {
                        HStack {
                            Spacer()
                            Button("Remove Key", role: .destructive) {
                                collinsKeyDraft = ""
                                appState.clearCollinsKey()
                            }
                            .controlSize(.small)
                        }
                    }
                }
                .padding(16)
                .adaptiveGlassCard(cornerRadius: 14)

                Text("Your key is stored locally on this Mac and only sent to api.collinsdictionary.com when Collins lookups are enabled and verified.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(22)
        }
    }

    @ViewBuilder
    private var collinsStatusBadge: some View {
        switch appState.collinsKeyStatus {
        case .notConfigured:
            Text("Not Configured")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(.primary.opacity(0.08)))
        case .verifying:
            Text("Verifying…")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.blue)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(.blue.opacity(0.14)))
        case .valid:
            Text(appState.isCollinsEnabled ? "Active" : "Paused")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(appState.isCollinsEnabled ? .green : .orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill((appState.isCollinsEnabled ? Color.green : Color.orange).opacity(0.14)))
        case .invalid:
            Text("Invalid Key")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(.red.opacity(0.14)))
        }
    }

    // MARK: - Bookmarks Tab

    private var bookmarksTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Saved Words")
                        .font(.system(size: 20, weight: .bold))
                    Spacer()
                    if !appState.history.isEmpty {
                        Button("Clear History") {
                            appState.clearHistory()
                        }
                        .controlSize(.small)
                    }
                }

                if appState.bookmarks.isEmpty {
                    Text("No bookmarked words yet. Click the bookmark icon in the popup to save words for later review.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .adaptiveGlassCard()
                } else {
                    VStack(spacing: 8) {
                        ForEach(appState.bookmarks) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(item.word)
                                            .font(.system(size: 14, weight: .semibold))
                                        Text(item.languageCode.uppercased())
                                            .font(.system(size: 10, weight: .bold, design: .rounded))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Capsule().fill(.orange.opacity(0.15)))
                                            .foregroundStyle(.orange)
                                    }
                                    Text(item.primaryGloss)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    appState.performLookup(
                                        word: item.word,
                                        preferredLanguageCode: item.languageCode,
                                        showPopup: true
                                    )
                                } label: {
                                    Text("Look Up")
                                }
                                .controlSize(.small)

                                Button(role: .destructive) {
                                    appState.removeBookmark(item)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(12)
                            .adaptiveGlassCard(cornerRadius: 12)
                        }
                    }
                }
            }
            .padding(22)
        }
    }
}

// MARK: - Live Global Hotkey Recorder Control

struct HotkeyRecorderView: View {
    @Binding var combo: HotkeyCombo
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                Text(isRecording ? "Press shortcut…" : combo.displayString)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(isRecording ? .white : .primary)
                    .frame(minWidth: 112)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isRecording ? Color.accentColor : Color.primary.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isRecording ? Color.accentColor : Color.white.opacity(0.2), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)

            if combo != .defaultCombo {
                Button("Reset") {
                    combo = .defaultCombo
                }
                .controlSize(.small)
            }
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels recording
                stopRecording()
                return nil
            }
            let mods = HotkeyCombo.carbonModifiers(from: event.modifierFlags)
            // Require at least one modifier key (Control, Option, or Command)
            guard mods != 0 else { return nil }
            combo = HotkeyCombo(keyCode: UInt32(event.keyCode), modifiers: mods)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
