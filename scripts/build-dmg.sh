#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
SKIP_APP_BUILD=0
if [ "${1:-}" = "--skip-app-build" ]; then
    SKIP_APP_BUILD=1
fi
VOLUME_NAME="CCNotify"
DMG_NAME="CCNotify-1.0.0.dmg"
WORK_DIR="$ROOT/.build/dmg"
STAGING_DIR="$WORK_DIR/staging"
MOUNT_DIR="/Volumes/$VOLUME_NAME"
BACKGROUND="$WORK_DIR/background.png"
RW_DMG="$WORK_DIR/CCNotify-rw.dmg"
OUTPUT_DMG="$ROOT/dist/$DMG_NAME"

cleanup() {
    if [ -d "$MOUNT_DIR" ]; then
        hdiutil detach "$MOUNT_DIR" -quiet || true
    fi
}
trap cleanup EXIT

echo "[1/6] Building the app"
if [ "$SKIP_APP_BUILD" = "1" ]; then
    if [ ! -d "$ROOT/dist/CCNotify.app" ]; then
        echo "dist/CCNotify.app is missing; run scripts/build-app.sh first." >&2
        exit 1
    fi
    echo "Using the existing dist/CCNotify.app"
else
    "$ROOT/scripts/build-app.sh" release
fi

rm -rf "$WORK_DIR"
mkdir -p "$STAGING_DIR/.background" "$ROOT/dist"

ditto "$ROOT/dist/CCNotify.app" "$STAGING_DIR/CCNotify.app"
ln -s /Applications "$STAGING_DIR/Applications"

env CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/ccnotify-clang-cache}" \
    swift "$ROOT/scripts/compose-dmg-background.swift" \
    "$ROOT/Resources/DMG/background-source.png" \
    "$BACKGROUND"
cp "$BACKGROUND" "$STAGING_DIR/.background/background.png"

echo "[2/6] Creating the writable disk image"
hdiutil create \
    -volname "$VOLUME_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDRW \
    -fs HFS+ \
    "$RW_DMG" >/dev/null

if [ -d "$MOUNT_DIR" ]; then
    echo "The $MOUNT_DIR volume is already mounted. Unmount it and try again." >&2
    exit 1
fi

echo "[3/6] Mounting the disk image"
hdiutil attach "$RW_DMG" \
    -readwrite \
    -noverify \
    -noautoopen >/dev/null

SetFile -a V "$MOUNT_DIR/.background"

echo "[4/6] Configuring the Finder view"
osascript <<APPLESCRIPT
tell application "Finder"
    with timeout of 20 seconds
        tell disk "$VOLUME_NAME"
            open
            set current view of container window to icon view
            set toolbar visible of container window to false
            set statusbar visible of container window to false
            set pathbar visible of container window to false
            set bounds of container window to {120, 120, 780, 520}
            set theViewOptions to icon view options of container window
            set arrangement of theViewOptions to not arranged
            set icon size of theViewOptions to 96
            set text size of theViewOptions to 13
            set background picture of theViewOptions to file ".background:background.png"
            set position of item "CCNotify.app" of container window to {180, 210}
            set position of item "Applications" of container window to {480, 210}
            update without registering applications
            delay 2
            close
        end tell
    end timeout
end tell
APPLESCRIPT

sync
echo "[5/6] Compressing the DMG"
hdiutil detach "$MOUNT_DIR" -quiet
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$OUTPUT_DMG" >/dev/null
codesign --force --sign - "$OUTPUT_DMG"

trap - EXIT
echo "[6/6] Done"
echo "$OUTPUT_DMG"
