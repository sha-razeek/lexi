# Lexi — Modern Glass macOS Menu Bar Dictionary

**Lexi** is a native macOS menu bar dictionary app built with Swift, SwiftUI, and AppKit's Liquid Glass (`NSGlassEffectView` / `.glassEffect`) for instant, 100% offline lookups — **zero macOS permissions required**.

## Features

- **Instant Quick Lookup Shortcut**: Press **`⌃⌥D`** anywhere on your Mac (customizable in Settings) to summon the floating Liquid Glass lookup popup, immediately focus the search bar, type any word with live `↑`/`↓` autocomplete suggestions, and press `↩` for offline definitions.
- **Zero Permissions Needed**: Uses Carbon global hotkeys — no Accessibility, Screen Recording, or Input Monitoring permissions required.
- **100% Offline Kaikki.org Dictionaries**:
  - Pre-built offline SQLite databases for **English (`en`)** and **Indonesian (`id`)** downloaded from [kaikki.org](https://kaikki.org/dictionary/).
  - Lemmatization & inflection indexing (e.g. `running` → `run`, `mengecat` → `cat`, `buku-buku` → `buku`).
  - Pronunciations (IPA + offline native `AVSpeechSynthesizer` audio in the word's language), examples with translations, clickable synonyms/antonyms, and collapsible etymology.
- **Expandable Language & API Architecture**:
  - Each offline language is a self-contained `.sqlite` pack stored in `~/Library/Application Support/Lexi/Dictionaries/`.
  - Download additional languages directly from **Settings → Languages** (Malay, Spanish, French, German, Japanese, Korean, Chinese, Dutch, Italian, Portuguese, Arabic, Hindi, Russian) or import any custom Kaikki `.jsonl` / `.jsonl.gz` / `.sqlite` file.
  - **Optional Collins Dictionary API** (**Settings → Online APIs**): Paste and verify your own `api.collinsdictionary.com` key to enrich lookups with a live **Collins** tab alongside offline dictionaries (Collins is only queried when a valid key is verified and enabled).
- **Modern Liquid Glass UI**:
  - Native macOS 26+ Liquid Glass (`NSGlassEffectView` & SwiftUI `.glassEffect`) with automatic ultra-thin vibrancy fallback on macOS 15.
  - Spotlight-style centered popup (or near mouse cursor), drag-to-pin, history, and bookmarks.

## Getting Started

1. **Launch `Lexi.app`** (double-click `Lexi.app` in this folder, or move it to `/Applications`).
2. Press **`⌃⌥D`** anywhere on your Mac and start typing an English or Indonesian word!
3. Click the **Lexi** book icon in your menu bar to browse recent lookups, saved bookmarks, or open **Languages & Settings**.

## Building from Source

```bash
# 1. Download & index offline English and Indonesian dictionaries from kaikki.org
./Scripts/download_dictionaries.sh

# 2. Build Lexi.app and bundle the offline SQLite dictionaries
./Scripts/build_app.sh
```
