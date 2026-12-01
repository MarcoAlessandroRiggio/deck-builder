#!/bin/sh
# Crea build/DeckBuilder.app (firma locale, solo per questo Mac).
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# La CI passa il numero della corsa; 0 è una compilazione locale, che non si aggiorna da sola.
BUILD_NUMBER="${BUILD_NUMBER:-0}"

xcrun swift build -c release
APP=build/DeckBuilder.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(xcrun swift build -c release --show-bin-path)/DeckBuilder" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.deckbuilder</string>
  <key>CFBundleName</key><string>Deck Builder</string>
  <key>CFBundleExecutable</key><string>DeckBuilder</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.$BUILD_NUMBER</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleDevelopmentRegion</key><string>it</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Creata $APP"
