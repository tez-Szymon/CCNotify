#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
CONFIGURATION="${1:-release}"
APP="$ROOT/dist/CCNotify.app"
ASSET_DIR="$ROOT/.build/ccnotify-assets"

cd "$ROOT"
swift build -c "$CONFIGURATION" --disable-sandbox
"$ROOT/scripts/generate-icon.sh" "$ROOT/Resources/AppIcon-source.png" "$ASSET_DIR/AppIcon.icns"

BIN_DIR="$(swift build -c "$CONFIGURATION" --show-bin-path)"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/CCNotify" "$APP/Contents/MacOS/CCNotify"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ASSET_DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP"

echo "$APP"
