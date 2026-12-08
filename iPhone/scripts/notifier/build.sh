#!/bin/bash
# Compila l'app di supporto per le notifiche in "$1" (Notifier.app) e la firma ad hoc.
# Uso: build.sh <cartella destinazione> <bundle id>
set -eu
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DEST="$1/Notifier.app"
BUNDLE_ID="$2"
SRC="$(cd "$(dirname "$0")" && pwd)/main.swift"

rm -rf "$DEST"
mkdir -p "$DEST/Contents/MacOS"
xcrun swiftc -O "$SRC" -o "$DEST/Contents/MacOS/Notifier" -framework AppKit -framework UserNotifications
cat > "$DEST/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>Deck Builder per iPhone</string>
  <key>CFBundleDisplayName</key><string>Deck Builder per iPhone</string>
  <key>CFBundleExecutable</key><string>Notifier</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
codesign --force --sign - "$DEST" >/dev/null 2>&1
echo "$DEST"
