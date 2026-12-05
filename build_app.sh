#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$ROOT_DIR/SoraShot.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

mkdir -p /tmp/clang-cache
CLANG_MODULE_CACHE_PATH=/tmp/clang-cache swift build -c release --disable-sandbox --package-path "$ROOT_DIR"

BIN_PATH="$ROOT_DIR/.build/release/SoraShot"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
CLANG_MODULE_CACHE_PATH=/tmp/clang-cache swift "$ROOT_DIR/make_icon.swift" "$RESOURCES_DIR/AppIcon.icns"
cp "$BIN_PATH" "$MACOS_DIR/SoraShot"
cp "$ROOT_DIR/Info.plist" "$CONTENTS_DIR/Info.plist"
strip "$MACOS_DIR/SoraShot" 2>/dev/null || true

# Ad-hoc sign so macOS Gatekeeper / Screen Recording TCC keeps a stable identity
codesign --force --deep --sign - "$APP_DIR"
touch "$APP_DIR"

ZIP_PATH="$ROOT_DIR/SoraShot.zip"
rm -f "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo "Built: $APP_DIR"
echo "Zipped: $ZIP_PATH"
du -sh "$APP_DIR" "$ZIP_PATH"
