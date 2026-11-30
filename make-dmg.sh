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
hdiutil create -volname "Deck Builder" -srcfolder "$STAGE" -ov -format UDZO build/DeckBuilder.dmg
echo "Creato build/DeckBuilder.dmg"
