#!/bin/zsh
set -euo pipefail

SOURCE="${1:?Provide the source PNG file}"
OUTPUT="${2:?Provide the destination ICNS file}"
ICONSET="${OUTPUT:r}.iconset"

rm -rf "$ICONSET"
mkdir -p "$ICONSET" "${OUTPUT:h}"

for specification in \
    "16 icon_16x16.png" \
    "32 icon_16x16@2x.png" \
    "32 icon_32x32.png" \
    "64 icon_32x32@2x.png" \
    "128 icon_128x128.png" \
    "256 icon_128x128@2x.png" \
    "256 icon_256x256.png" \
    "512 icon_256x256@2x.png" \
    "512 icon_512x512.png" \
    "1024 icon_512x512@2x.png"
do
    size="${specification%% *}"
    filename="${specification#* }"
    sips --resampleHeightWidth "$size" "$size" "$SOURCE" --out "$ICONSET/$filename" >/dev/null
done

SCRIPT_DIR="${0:A:h}"
env CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/ccnotify-clang-cache}" \
    swift "$SCRIPT_DIR/create-icns.swift" "$ICONSET" "$OUTPUT"
rm -rf "$ICONSET"
