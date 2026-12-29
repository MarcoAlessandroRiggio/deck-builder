#!/bin/sh
# Crea build/DeckBuilder.app, firmata con il certificato Apple Development se c'è (altrimenti ad hoc).
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# La CI passa il numero della corsa; 0 è una compilazione locale, che non si aggiorna da sola.
BUILD_NUMBER="${BUILD_NUMBER:-0}"
# Finisce nell'Info.plist come versione: dev'essere un numero, altrimenti l'aggiornamento automatico non lo capisce.
case "$BUILD_NUMBER" in
    ''|*[!0-9]*) echo "BUILD_NUMBER deve essere un numero intero (era: $BUILD_NUMBER)" >&2; exit 1 ;;
esac

xcrun swift build -c release
APP=build/DeckBuilder.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp icon/AppIcon.icns "$APP/Contents/Resources/"
cp "$(xcrun swift build -c release --show-bin-path)/DeckBuilder" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.deckbuilder</string>
  <key>CFBundleName</key><string>Deck Builder</string>
  <key>CFBundleExecutable</key><string>DeckBuilder</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.$BUILD_NUMBER</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleDevelopmentRegion</key><string>it</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Con un certificato Apple macOS riconosce l'app anche dopo un aggiornamento e non richiede di nuovo il
# Portachiavi; con la firma ad hoc ogni versione è un'app diversa. SIGN_IDENTITY=- forza la firma ad hoc.
SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
if [ -n "$SIGN_IDENTITY" ] && [ "$SIGN_IDENTITY" != "-" ]; then
    # La marca temporale tiene valida la firma anche dopo la scadenza del certificato.
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$APP"
    echo "Creata $APP (firmata con il certificato Apple Development)"
else
    codesign --force --sign - "$APP"
    echo "Creata $APP (firma ad hoc)"
fi
