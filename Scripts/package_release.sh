#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-1.0.0}"
OUT_DIR="$ROOT_DIR/.build/release-assets"
STAGE_DMG="$OUT_DIR/dmg-stage"
STAGE_LITE="$OUT_DIR/lite-stage"

if [[ ! -d "$ROOT_DIR/Lexi.app" ]]; then
    echo "==> Lexi.app not found; building first..."
    "$ROOT_DIR/Scripts/build_app.sh"
fi

rm -rf "$OUT_DIR"
mkdir -p "$STAGE_DMG" "$STAGE_LITE"

# 1. Full DMG (with bundled English + Indonesian offline dictionaries + Applications shortcut)
echo "==> Staging full macOS DMG (with English & Indonesian offline dictionaries)..."
cp -R "$ROOT_DIR/Lexi.app" "$STAGE_DMG/Lexi.app"
ln -s /Applications "$STAGE_DMG/Applications"

DMG_PATH="$OUT_DIR/Lexi-${VERSION}-macOS-arm64.dmg"
hdiutil create \
    -volname "Lexi ${VERSION}" \
    -srcfolder "$STAGE_DMG" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG_PATH"

# 2. Lite ZIP (app only; download any language in-app via Settings -> Languages)
echo "==> Staging lite macOS ZIP (download languages in-app)..."
cp -R "$ROOT_DIR/Lexi.app" "$STAGE_LITE/Lexi.app"
rm -rf "$STAGE_LITE/Lexi.app/Contents/Resources/Dictionaries"
codesign --force --deep --sign - --identifier com.lexi.dictionary "$STAGE_LITE/Lexi.app"

LITE_ZIP="$OUT_DIR/Lexi-${VERSION}-macOS-arm64-lite.zip"
ditto -c -k --sequesterRsrc --keepParent "$STAGE_LITE/Lexi.app" "$LITE_ZIP"

# 3. SHA-256 Checksums
(
    cd "$OUT_DIR"
    shasum -a 256 "$(basename "$DMG_PATH")" "$(basename "$LITE_ZIP")" > SHA256SUMS.txt
)

rm -rf "$STAGE_DMG" "$STAGE_LITE"
echo "==> Packaged release assets in $OUT_DIR:"
ls -lh "$OUT_DIR"
