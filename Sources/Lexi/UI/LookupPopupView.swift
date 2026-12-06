import AppKit
import SwiftUI

struct LookupPopupView: View {
    @Bindable var appState: AppState
    let onClose: () -> Void

    @State private var suggestions: [String] = []
    @State private var selectedSuggestionIndex: Int = -1
    @State private var showSuggestions = false
    @State private var showEtymology = false
    @State private var copiedToast = false
    @FocusState private var searchFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchHeaderBar

            if showSuggestions && !suggestions.isEmpty {
                suggestionsOverlayList
            } else {
                Divider().opacity(0.16)

                if let group = appState.activeLanguageGroup {
                    wordMetaBar(group: group)
                    Divider().opacity(0.12)
                    definitionScrollBody(group: group)
                } else if let result = appState.currentResult, result.isEmpty {
                    notFoundView(result: result)
                } else {
                    emptyLaunchView
                }
            }

            Divider().opacity(0.16)

            footerBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.36), .white.opacity(0.08), .white.opacity(0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
        )
        .onAppear {
            showEtymology = appState.showEtymologyByDefault
            focusAndSelectSearch()
        }
        .onChange(of: appState.searchFocusTrigger) { _, _ in
            focusAndSelectSearch()
        }
        .onChange(of: appState.currentResult?.query) { _, _ in
            showEtymology = appState.showEtymologyByDefault
            showSuggestions = false
            selectedSuggestionIndex = -1
        }
    }

    private func focusAndSelectSearch() {
        searchFieldFocused = true
        // Select existing text so typing immediately starts a fresh lookup
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
        }
    }

    private func submitSearch() {
        if showSuggestions, suggestions.indices.contains(selectedSuggestionIndex) {
            let chosen = suggestions[selectedSuggestionIndex]
            showSuggestions = false
            appState.performLookup(word: chosen)
        } else {
            let trimmed = appState.popupSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            showSuggestions = false
            appState.performLookup(word: trimmed)
        }
    }

    // MARK: - Always-Ready Search Header

    private var searchHeaderBar: some View {
        HStack(spacing: 8) {
            if !appState.navigationStack.isEmpty {
                GlassIconButton(systemName: "chevron.left", helpText: "Back") {
                    appState.navigateBack()
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)

                TextField("Type a word to define…", text: $appState.popupSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, weight: .medium))
                    .focused($searchFieldFocused)
                    .onSubmit { submitSearch() }
                    .onKeyPress(.downArrow) {
                        guard showSuggestions, !suggestions.isEmpty else { return .ignored }
                        selectedSuggestionIndex = min(suggestions.count - 1, selectedSuggestionIndex + 1)
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        guard showSuggestions, !suggestions.isEmpty else { return .ignored }
                        selectedSuggestionIndex = max(-1, selectedSuggestionIndex - 1)
                        return .handled
                    }
                    .onChange(of: appState.popupSearchText) { _, newValue in
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty {
                            suggestions = []
                            showSuggestions = false
                            selectedSuggestionIndex = -1
                            return
                        }
                        if let currentQuery = appState.currentResult?.query,
                           currentQuery.caseInsensitiveCompare(trimmed) == .orderedSame {
                            return
                        }
                        suggestions = appState.dictionaryManager.autocomplete(prefix: trimmed, limit: 7)
                        showSuggestions = !suggestions.isEmpty
                        selectedSuggestionIndex = -1
                    }

                if !appState.popupSearchText.isEmpty {
                    Button {
                        appState.clearCurrentLookup()
                        suggestions = []
                        showSuggestions = false
                        searchFieldFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .adaptiveGlassCard(cornerRadius: 12)

            GlassIconButton(
                systemName: appState.isPopupPinned ? "pin.fill" : "pin",
                isActive: appState.isPopupPinned,
                activeColor: .accentColor,
                helpText: appState.isPopupPinned ? "Unpin popup" : "Pin popup"
            ) {
                appState.isPopupPinned.toggle()
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .padding(.bottom, 10)
    }

    // MARK: - Live Autocomplete List

    private var suggestionsOverlayList: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.14)
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(Array(suggestions.enumerated()), id: \.element) { idx, word in
                        let isHighlighted = idx == selectedSuggestionIndex
                        Button {
                            showSuggestions = false
                            appState.performLookup(word: word)
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(isHighlighted ? Color.accentColor : Color.secondary)
                                Text(word)
                                    .font(.system(size: 14, weight: isHighlighted ? .semibold : .medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if isHighlighted {
                                    Text("↩")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isHighlighted ? Color.accentColor.opacity(0.18) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Word Header & Language Switcher

    private func wordMetaBar(group: LanguageLookupGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(group.matchedWord)
                            .font(.system(size: 24, weight: .bold))
                            .tracking(-0.4)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)

                        if let ipa = group.primaryIPA {
                            Text(ipa)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    if let lemma = group.lemmaNote {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("Form of \(lemma.lemma)")
                                .font(.system(size: 11, weight: .medium))
                            if let tags = lemma.tags, !tags.isEmpty {
                                Text("(\(tags))")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    GlassIconButton(systemName: "speaker.wave.2.fill", helpText: "Pronounce") {
                        appState.speakCurrentWord()
                    }
                    GlassIconButton(
                        systemName: isCurrentBookmarked ? "bookmark.fill" : "bookmark",
                        isActive: isCurrentBookmarked,
                        activeColor: .orange,
                        helpText: "Bookmark"
                    ) {
                        appState.toggleBookmarkForCurrent()
                    }
                }
            }

            if let result = appState.currentResult, !result.groups.isEmpty {
                HStack(spacing: 6) {
                    ForEach(result.groups) { langGroup in
                        let selected = appState.activeLanguageGroup?.languageCode == langGroup.languageCode
                        Button {
                            withAnimation(.spring(duration: 0.22)) {
                                appState.selectedLanguageCode = langGroup.languageCode
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Color(hex: langGroup.accentHex))
                                    .frame(width: 6, height: 6)
                                Text(langGroup.languageName)
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                Text("\(langGroup.entries.count)")
                                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .foregroundStyle(selected ? .primary : .secondary)
                            .adaptiveGlassPill(
                                tint: selected ? Color(hex: langGroup.accentHex) : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    if appState.isLoadingCollins {
                        HStack(spacing: 4) {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.75)
                            Text("Collins")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                    }
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var isCurrentBookmarked: Bool {
        guard let group = appState.activeLanguageGroup else { return false }
        return appState.isBookmarked(word: group.matchedWord, languageCode: group.languageCode)
    }

    // MARK: - Definition Body

    private func definitionScrollBody(group: LanguageLookupGroup) -> some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(group.entries) { entry in
                    entrySection(entry: entry, languageCode: group.languageCode)
                }

                if !group.allSynonyms.isEmpty || !group.allAntonyms.isEmpty {
                    relatedWordsCard(
                        synonyms: group.allSynonyms,
                        antonyms: group.allAntonyms,
                        languageCode: group.languageCode
                    )
                }

                if let etymology = group.firstEtymology {
                    etymologySection(etymology)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private func entrySection(entry: DictionaryEntry, languageCode: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(entry.displayPOS.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(Color.posAccent(for: entry.pos))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.posAccent(for: entry.pos).opacity(0.14))
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.posAccent(for: entry.pos).opacity(0.28), lineWidth: 0.6)
                            )
                    )

                if let entryIPA = entry.ipas.first?.ipa, entryIPA != appState.activeLanguageGroup?.primaryIPA {
                    Text(entryIPA)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }

            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(entry.senses.prefix(appState.compactMode ? 4 : 10).enumerated()), id: \.offset) { index, sense in
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(index + 1).")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.tertiary)
                            .frame(width: 18, alignment: .trailing)

                        VStack(alignment: .leading, spacing: 4) {
                            if let tags = sense.tags, !tags.isEmpty {
                                HStack(spacing: 4) {
                                    ForEach(tags.prefix(3), id: \.self) { tag in
                                        Text(tag)
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                    .fill(.primary.opacity(0.06))
                                            )
                                    }
                                }
                            }

                            Text(sense.gloss)
                                .font(.system(size: 13.5))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)

                            if let formOf = sense.formOf, !formOf.isEmpty {
                                HStack(spacing: 5) {
                                    Text("See:")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tertiary)
                                    ForEach(formOf, id: \.self) { lemma in
                                        Button(lemma) {
                                            appState.performLookup(
                                                word: lemma,
                                                preferredLanguageCode: languageCode,
                                                pushToStack: true
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }

                            if !appState.compactMode, let examples = sense.examples, !examples.isEmpty {
                                ForEach(examples.prefix(2)) { ex in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("“\(ex.text)”")
                                            .font(.system(size: 12))
                                            .italic()
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                        if let translation = ex.translation {
                                            Text(translation)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(.tertiary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    .padding(.leading, 8)
                                    .overlay(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 1)
                                            .fill(Color.posAccent(for: entry.pos).opacity(0.45))
                                            .frame(width: 2)
                                    }
                                    .padding(.top, 2)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func relatedWordsCard(synonyms: [String], antonyms: [String], languageCode: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !synonyms.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("SYNONYMS")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    FlowLayout(spacing: 5) {
                        ForEach(synonyms, id: \.self) { syn in
                            Button {
                                appState.performLookup(
                                    word: syn,
                                    preferredLanguageCode: languageCode,
                                    pushToStack: true
                                )
                            } label: {
                                Text(syn)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.primary.opacity(0.88))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        Capsule()
                                            .fill(.primary.opacity(0.065))
                                            .overlay(
                                                Capsule()
                                                    .strokeBorder(.white.opacity(0.15), lineWidth: 0.5)
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if !antonyms.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("ANTONYMS")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    FlowLayout(spacing: 5) {
                        ForEach(antonyms, id: \.self) { ant in
                            Button {
                                appState.performLookup(
                                    word: ant,
                                    preferredLanguageCode: languageCode,
                                    pushToStack: true
                                )
                            } label: {
                                Text(ant)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        Capsule()
                                            .fill(.red.opacity(0.08))
                                            .overlay(
                                                Capsule()
                                                    .strokeBorder(.red.opacity(0.22), lineWidth: 0.5)
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(10)
        .adaptiveGlassCard(cornerRadius: 12)
    }

    private func etymologySection(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.spring(duration: 0.2)) {
                    showEtymology.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: showEtymology ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("ETYMOLOGY")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .tracking(0.6)
                    Spacer()
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            if showEtymology {
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(10)
        .adaptiveGlassCard(cornerRadius: 12)
    }

    // MARK: - Not Found & Empty States

    private func notFoundView(result: LookupResult) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No offline entry for “\(result.query)”")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Searched \(appState.dictionaryManager.enabledPacks.map(\.displayName).joined(separator: ", "))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }

                if appState.isLoadingCollins {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Checking Collins Dictionary…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .adaptiveGlassCard(cornerRadius: 10)
                }

                if !result.suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("DID YOU MEAN")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                        FlowLayout(spacing: 6) {
                            ForEach(result.suggestions, id: \.self) { suggestion in
                                Button {
                                    appState.performLookup(word: suggestion)
                                } label: {
                                    Text(suggestion)
                                        .font(.system(size: 12, weight: .medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .adaptiveGlassPill(interactive: true)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private var emptyLaunchView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !appState.history.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("RECENT LOOKUPS")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    appState.clearHistory()
                                }
                            } label: {
                                Text("Clear")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        FlowLayout(spacing: 6) {
                            ForEach(appState.history.prefix(12)) { item in
                                Button {
                                    appState.performLookup(word: item.word, preferredLanguageCode: item.primaryLanguageCode)
                                } label: {
                                    Text(item.word)
                                        .font(.system(size: 12, weight: .medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4.5)
                                        .adaptiveGlassPill(interactive: true)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if !appState.bookmarks.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("SAVED WORDS")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                        FlowLayout(spacing: 6) {
                            ForEach(appState.bookmarks.prefix(10)) { item in
                                Button {
                                    appState.performLookup(word: item.word, preferredLanguageCode: item.languageCode)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "bookmark.fill")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.orange)
                                        Text(item.word)
                                            .font(.system(size: 12, weight: .medium))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4.5)
                                    .adaptiveGlassPill(interactive: true)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if appState.history.isEmpty && appState.bookmarks.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "character.book.closed.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text("Type any English or Indonesian word above")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("Press ↩ to look up • ↑↓ for suggestions • Esc to close")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                }
            }
            .padding(16)
        }
    }

    // MARK: - Footer Bar

    private var footerBar: some View {
        HStack(spacing: 10) {
            let isOnlineTab = appState.activeLanguageGroup?.isOnline == true
            HStack(spacing: 5) {
                Circle()
                    .fill(isOnlineTab ? Color(hex: "#EC4899") : Color.green.opacity(0.85))
                    .frame(width: 6, height: 6)
                Text(
                    isOnlineTab
                        ? (appState.activeLanguageGroup?.sourceLabel ?? "Online • Collins")
                        : "Offline • \(appState.dictionaryManager.enabledPacks.map(\.badgeText).joined(separator: " / "))"
                )
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            }

            Spacer()

            if appState.activeLanguageGroup != nil {
                Button {
                    appState.copyCurrentDefinition()
                    withAnimation { copiedToast = true }
                    Task {
                        try? await Task.sleep(for: .seconds(1.2))
                        withAnimation { copiedToast = false }
                    }
                } label: {
                    Label(copiedToast ? "Copied" : "Copy", systemImage: copiedToast ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(copiedToast ? .green : .secondary)
                }
                .buttonStyle(.plain)
            }

            Text("\(appState.hotkeyCombo.displayString) toggle • Esc close")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
