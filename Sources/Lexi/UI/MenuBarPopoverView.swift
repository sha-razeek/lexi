import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var appState: AppState
    let onOpenSettings: () -> Void
    let onLookupInPopup: (String, String?) -> Void

    @State private var searchText = ""
    @State private var selectedTab: PopoverTab = .recent
    @State private var languageFilter: String? = nil
    @State private var suggestions: [String] = []
    @FocusState private var isSearchFocused: Bool

    enum PopoverTab: String, CaseIterable {
        case recent = "Recent"
        case saved = "Saved"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar: App brand + Shortcut pill
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: "#6366F1"), Color(hex: "#38BDF8")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 22, height: 22)
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text("Lexi")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                }

                Spacer()

                HStack(spacing: 4) {
                    Text("Shortcut")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text(appState.hotkeyCombo.displayString)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .adaptiveGlassPill(interactive: false)
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 10)

            // Instant search box
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("Search offline dictionaries…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused($isSearchFocused)
                    .onSubmit {
                        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !q.isEmpty else { return }
                        onLookupInPopup(q, languageFilter)
                    }
                    .onChange(of: searchText) { _, newValue in
                        suggestions = appState.dictionaryManager.autocomplete(
                            prefix: newValue,
                            languageFilter: languageFilter,
                            limit: 7
                        )
                    }

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        suggestions = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7.5)
            .adaptiveGlassCard(cornerRadius: 11)
            .padding(.horizontal, 14)

            // Installed language filter chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    filterChip(title: "All", code: nil, accent: .accentColor)
                    ForEach(appState.dictionaryManager.enabledPacks) { pack in
                        filterChip(
                            title: pack.displayName,
                            code: pack.code,
                            accent: Color(hex: pack.accentHex)
                        )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
            }

            Divider().opacity(0.15)

            // Main list area: Autocomplete suggestions OR Recent/Saved
            if !suggestions.isEmpty {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(suggestions, id: \.self) { word in
                            Button {
                                onLookupInPopup(word, languageFilter)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tertiary)
                                    Text(word)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(HoverHighlightRowStyle())
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    // Segmented tab pill
                    HStack(spacing: 4) {
                        ForEach(PopoverTab.allCases, id: \.self) { tab in
                            Button {
                                withAnimation(.spring(duration: 0.2)) {
                                    selectedTab = tab
                                }
                            } label: {
                                Text(tab.rawValue)
                                    .font(.system(size: 11.5, weight: selectedTab == tab ? .semibold : .medium))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(selectedTab == tab ? Color.primary.opacity(0.1) : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                    .padding(.horizontal, 14)
                    .padding(.top, 9)
                    .padding(.bottom, 6)

                    ScrollView {
                        if selectedTab == .recent {
                            recentList
                        } else {
                            bookmarksList
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity)
            }

            Divider().opacity(0.15)

            // Bottom action bar
            HStack(spacing: 10) {
                Button {
                    onOpenSettings()
                } label: {
                    Label("Languages & Settings", systemImage: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Spacer()

                Text("\(appState.dictionaryManager.enabledPacks.count) offline")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Quit Lexi")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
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
            isSearchFocused = true
        }
    }

    private func filterChip(title: String, code: String?, accent: Color) -> some View {
        let selected = languageFilter == code
        return Button {
            languageFilter = code
            if !searchText.isEmpty {
                suggestions = appState.dictionaryManager.autocomplete(
                    prefix: searchText,
                    languageFilter: code,
                    limit: 7
                )
            }
        } label: {
            HStack(spacing: 4) {
                if code != nil {
                    Circle()
                        .fill(accent)
                        .frame(width: 5.5, height: 5.5)
                }
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(selected ? .primary : .secondary)
            .adaptiveGlassPill(tint: selected ? accent : nil, interactive: true)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var recentList: some View {
        if appState.history.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 20))
                    .foregroundStyle(.tertiary)
                Text("Press \(appState.hotkeyCombo.displayString) anywhere to look up a word")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
            .padding(.horizontal, 16)
        } else {
            VStack(spacing: 2) {
                HStack {
                    Text("\(appState.history.count) recent")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            appState.clearHistory()
                        }
                    } label: {
                        Label("Clear", systemImage: "trash")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 3)

                ForEach(appState.history.prefix(20)) { item in
                    Button {
                        onLookupInPopup(item.word, item.primaryLanguageCode)
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(item.word)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)
                                if let gloss = item.primaryGloss {
                                    Text(gloss)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            if let code = item.primaryLanguageCode {
                                Text(code.uppercased())
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(.primary.opacity(0.07)))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(HoverHighlightRowStyle())
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private var bookmarksList: some View {
        if appState.bookmarks.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "bookmark")
                    .font(.system(size: 20))
                    .foregroundStyle(.tertiary)
                Text("Bookmark definitions to review them here")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        } else {
            VStack(spacing: 2) {
                ForEach(appState.bookmarks) { item in
                    Button {
                        onLookupInPopup(item.word, item.languageCode)
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(item.word)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text(item.primaryGloss)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(item.languageCode.uppercased())
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(.orange.opacity(0.14)))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(HoverHighlightRowStyle())
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
        }
    }
}

private struct HoverHighlightRowStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? Color.primary.opacity(0.12)
                            : (hovered ? Color.primary.opacity(0.07) : Color.clear)
                    )
            )
            .onHover { hovered = $0 }
    }
}
