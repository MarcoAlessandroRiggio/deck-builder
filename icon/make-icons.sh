#!/bin/sh
# Rifà le icone delle app da icon/icona.swift. Serve solo se cambia il disegno: i risultati sono nel repository.
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
xcrun swiftc icona.swift -o "$TMP/icona"
mkdir "$TMP/AppIcon.iconset"
for size in 16 32 128 256 512; do
    "$TMP/icona" mac "$size" "$TMP/AppIcon.iconset/icon_${size}x${size}.png"
    "$TMP/icona" mac "$((size * 2))" "$TMP/AppIcon.iconset/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$TMP/AppIcon.iconset" -o AppIcon.icns
"$TMP/icona" iphone 1024 ../iPhone/App/Assets.xcassets/AppIcon.appiconset/icon.png
echo "Icone aggiornate"
