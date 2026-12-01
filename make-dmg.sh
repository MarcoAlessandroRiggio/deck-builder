#!/bin/sh
# Impacchetta build/DeckBuilder.app in un DMG: si installa trascinando l'app in Applicazioni.
set -eu
cd "$(dirname "$0")"
APP=build/DeckBuilder.app
[ -d "$APP" ] || { echo "Manca $APP: esegui prima ./build-app.sh" >&2; exit 1; }

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG=build/DeckBuilder.dmg
rm -f "$DMG"
# hdiutil create è deprecato (e sul runner con macOS 27 ha iniziato a fallire): si usa diskutil dove c'è.
if diskutil image create from -h >/dev/null 2>&1; then
    diskutil image create from --format UDZO --volumeName "Deck Builder" "$STAGE" "$DMG"
else
    hdiutil create -volname "Deck Builder" -srcfolder "$STAGE" -format UDZO "$DMG"
fi
echo "Creato build/DeckBuilder.dmg"
