# Lexi — Modern Glass macOS Menu Bar Dictionary

**Lexi** is a native macOS menu bar dictionary app built with Swift, SwiftUI, and macOS Liquid Glass (`NSGlassEffectView` / `.glassEffect`) for instant, 100% offline lookups — **zero macOS permissions required**.

<p align="center">
  <img src="docs/screenshots/lookup-popup.jpg" alt="Lexi Liquid Glass Quick Lookup Popup" width="760" />
</p>

## Download & Installation

Grab the latest Apple Silicon (`arm64`, macOS 15+) installer from [GitHub Releases](https://github.com/sha-razeek/lexi/releases/latest):

- **`Lexi-1.0.0-macOS-arm64.dmg`** — Full installer with pre-bundled offline **English** (1.36M words) and **Indonesian** (35K words) dictionaries.
- **`Lexi-1.0.0-macOS-arm64-lite.zip`** — Lightweight app bundle; download any language on demand inside **Settings → Languages**.

### Installing an Unsigned App on macOS

Lexi is distributed as an **unsigned / ad-hoc signed** open-source app (not notarized with a paid Apple Developer certificate). When you download and open it for the first time, macOS Gatekeeper may warn that *"Apple could not verify Lexi"* or *"Lexi is damaged and can't be opened"*.

1. Drag **`Lexi.app`** into your **`/Applications`** folder.
2. **Option A — System Settings (GUI):**
   - Double-click **`Lexi.app`** once and dismiss the warning.
   - Open **System Settings → Privacy & Security**, scroll down to the **Security** section, and click **Open Anyway** next to Lexi.
   - Confirm by clicking **Open** (you only need to do this once).
3. **Option B — Terminal (one command):**
   ```bash
   xattr -cr /Applications/Lexi.app
   open /Applications/Lexi.app
   ```
   *(Clears the `com.apple.quarantine` download flag on `Lexi.app`.)*

## Features

- **Instant Quick Lookup Shortcut (`⌃⌥D`)**: Press **`⌃⌥D`** anywhere on your Mac (customizable in Settings) to open the floating Liquid Glass lookup popup ready to type immediately, with live `↑`/`↓` autocomplete suggestions and `↩` to define.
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
  - Spotlight-style centered popup (or near mouse cursor), drag-to-pin, history with one-click clear, and bookmarks.

<p align="center">
  <img src="docs/screenshots/settings-languages.jpg" alt="Lexi Offline Dictionaries Settings" width="760" />
</p>

## Getting Started

1. **Launch `Lexi.app`** (double-click `Lexi.app` or move it to `/Applications`). The quick-lookup popup opens ready to type right away.
2. Press **`⌃⌥D`** anywhere on your Mac and start typing an English or Indonesian word.
3. Click the **Lexi** bookmark icon in your menu bar to browse recent lookups, saved bookmarks, or open **Languages & Settings**.

## Building from Source

```bash
# 1. Download & index offline English and Indonesian dictionaries from kaikki.org
./Scripts/download_dictionaries.sh

# 2. Build Lexi.app and bundle the offline SQLite dictionaries
./Scripts/build_app.sh

# 3. (Optional) Package a macOS DMG & Lite ZIP for release
./Scripts/package_release.sh 1.0.0
```
