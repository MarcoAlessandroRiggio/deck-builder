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
# Sul runner della CI la creazione del disco a volte fallisce senza una ragione chiara (hdiutil create
# con "No such file", diskutil con errore 153): si riprova, alternando i due strumenti.
create() {
    if [ $(($1 % 2)) -eq 1 ] && diskutil image create from -h >/dev/null 2>&1; then
        diskutil image create from --format UDZO --volumeName "Deck Builder" "$STAGE" "$DMG"
    else
        hdiutil create -volname "Deck Builder" -srcfolder "$STAGE" -format UDZO "$DMG"
    fi
}
attempt=1
until create "$attempt"; do
    [ "$attempt" -lt 4 ] || { echo "Creazione del DMG non riuscita dopo $attempt tentativi" >&2; exit 1; }
    attempt=$((attempt + 1))
    rm -f "$DMG"
    sleep 5
done
echo "Creato build/DeckBuilder.dmg"
