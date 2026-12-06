#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Lexi"
APP_BUNDLE="$ROOT_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
APP_SUPPORT_DICT="$HOME/Library/Application Support/Lexi/Dictionaries"

echo "==> Building $APP_NAME (release)..."
cd "$ROOT_DIR"
mkdir -p "$ROOT_DIR/.build/release-direct"
BIN_PATH="$ROOT_DIR/.build/release-direct/$APP_NAME"
SDK_PATH="$(xcrun --show-sdk-path)"

PLUGIN_ARGS=()
XCODE_PLUGIN_DIR="/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"
if [[ -d "$XCODE_PLUGIN_DIR" ]]; then
    PLUGIN_ARGS=(-plugin-path "$XCODE_PLUGIN_DIR")
fi

swiftc -O -swift-version 6 -target arm64-apple-macosx15.0 \
    -sdk "$SDK_PATH" \
    -module-cache-path "${CLANG_MODULE_CACHE_PATH:-/tmp/lexi-clang-cache}" \
    "${PLUGIN_ARGS[@]}" \
    -lsqlite3 \
    -framework AppKit \
    -framework SwiftUI \
    -framework Carbon \
    -framework AVFoundation \
    -framework ServiceManagement \
    -parse-as-library \
    "$ROOT_DIR"/Sources/Lexi/App/*.swift \
    "$ROOT_DIR"/Sources/Lexi/Core/Capture/*.swift \
    "$ROOT_DIR"/Sources/Lexi/Core/Dictionary/*.swift \
    "$ROOT_DIR"/Sources/Lexi/Core/Speech/*.swift \
    "$ROOT_DIR"/Sources/Lexi/UI/*.swift \
    -o "$BIN_PATH"

if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: Binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# Generate sleek modern glass AppIcon.icns using Swift + AppKit
ICONSET_DIR="$ROOT_DIR/.build/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/lexi-clang-cache}" swift -module-cache-path "${CLANG_MODULE_CACHE_PATH:-/tmp/lexi-clang-cache}" - "$ICONSET_DIR" << 'EOF'
import AppKit

let outDir = CommandLine.arguments[1]
let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in sizes {
    let size = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = size * 0.08
    let rect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = rect.width * 0.23
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    // Deep glass indigo-to-cyan gradient
    let grad = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.20, blue: 0.48, alpha: 1.0),
        NSColor(calibratedRed: 0.26, green: 0.45, blue: 0.90, alpha: 1.0),
        NSColor(calibratedRed: 0.20, green: 0.72, blue: 0.88, alpha: 1.0)
    ])!
    grad.draw(in: bgPath, angle: -50)

    // Top specular glass highlight
    let highlightRect = NSRect(x: rect.minX + rect.width * 0.05, y: rect.midY, width: rect.width * 0.9, height: rect.height * 0.46)
    let highlightPath = NSBezierPath(roundedRect: highlightRect, xRadius: radius * 0.85, yRadius: radius * 0.85)
    let topGlass = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.32),
        NSColor.white.withAlphaComponent(0.0)
    ])!
    topGlass.draw(in: highlightPath, angle: -90)

    // Hairline glass border
    NSColor.white.withAlphaComponent(0.42).setStroke()
    bgPath.lineWidth = max(1.0, size * 0.014)
    bgPath.stroke()

    // Crisp modern sans-serif "Aa" glyph
    let font = NSFont.systemFont(ofSize: size * 0.40, weight: .bold)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white
    ]
    let glyph = NSAttributedString(string: "Aa", attributes: attrs)
    let gSize = glyph.size()
    glyph.draw(at: NSPoint(x: (size - gSize.width) / 2, y: (size - gSize.height) / 2 - size * 0.015))

    NSGraphicsContext.restoreGraphicsState()
    if name.contains("@2x") {
        rep.size = NSSize(width: size / 2, height: size / 2)
    }
    if let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
    }
}
EOF

sips -s format icns "$ICONSET_DIR/icon_512x512@2x.png" --out "$RESOURCES_DIR/AppIcon.icns" >/dev/null

# Write Info.plist (LSUIElement=true makes it a pure menu bar app)
cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Lexi</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.lexi.dictionary</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Lexi</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

# Bundle built SQLite dictionaries directly inside Lexi.app/Contents/Resources/Dictionaries
# (Uses APFS copy-on-write clone when available so it takes near-zero extra disk space)
if [[ -d "$ROOT_DIR/Data/dictionaries" ]]; then
    echo "==> Bundling offline SQLite dictionaries into $RESOURCES_DIR/Dictionaries..."
    mkdir -p "$RESOURCES_DIR/Dictionaries"
    for db in "$ROOT_DIR/Data/dictionaries"/*.sqlite; do
        [[ -e "$db" ]] || continue
        cp -c "$db" "$RESOURCES_DIR/Dictionaries/" 2>/dev/null || cp -f "$db" "$RESOURCES_DIR/Dictionaries/"
        echo "    Bundled $(basename "$db")"
    done
    # Also sync to ~/Library/Application Support/Lexi/Dictionaries if writable
    if mkdir -p "$APP_SUPPORT_DICT" 2>/dev/null; then
        for db in "$ROOT_DIR/Data/dictionaries"/*.sqlite; do
            [[ -e "$db" ]] || continue
            cp -c "$db" "$APP_SUPPORT_DICT/" 2>/dev/null || cp -f "$db" "$APP_SUPPORT_DICT/" 2>/dev/null || true
        done
    fi
fi

# Ad-hoc sign with consistent identifier so macOS Accessibility permissions persist
echo "==> Signing $APP_BUNDLE..."
codesign --force --deep --sign - --identifier com.lexi.dictionary "$APP_BUNDLE"

echo "==> Built successfully: $APP_BUNDLE"
