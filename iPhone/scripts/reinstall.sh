#!/bin/bash
# Reinstalla l'app sull'iPhone prima che scada la firma gratuita (7 giorni).
#
# Si lancia a mano (FORCE=1 forza la reinstallazione) o ogni poche ore dall'agente di sistema creato da
# install-agent.sh. Reinstalla solo se l'ultima installazione ha più di MAX_AGE_DAYS giorni; se in quel momento
# il telefono non è raggiungibile (spento, bloccato, fuori rete) riprova alla prossima esecuzione e, con la firma
# ormai vicina alla scadenza, manda una notifica.
#
# Variabili: DEVICE_ID (UDID o nome del telefono, se ce n'è più di uno), MAX_AGE_DAYS (4), WARN_AGE_DAYS (5).
set -u
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STATE="$HOME/Library/Application Support/DeckBuilderPhone"
LOG="$HOME/Library/Logs/DeckBuilderPhone/reinstall.log"
MAX_AGE_DAYS="${MAX_AGE_DAYS:-4}"
WARN_AGE_DAYS="${WARN_AGE_DAYS:-5}"
mkdir -p "$STATE" "$(dirname "$LOG")"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }
notify() { osascript -e "display notification \"$1\" with title \"Deck Builder per iPhone\"" >/dev/null 2>&1; }

# Una sola esecuzione per volta.
LOCK="$STATE/lock"
if ! mkdir "$LOCK" 2>/dev/null; then
    # Un blocco rimasto da più di un'ora è di un'esecuzione interrotta.
    if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +60 2>/dev/null)" ]; then rmdir "$LOCK"; mkdir "$LOCK" || exit 0; else exit 0; fi
fi
trap 'rmdir "$LOCK"' EXIT

NOW=$(date +%s)
LAST=$(cat "$STATE/last-install" 2>/dev/null || echo 0)
AGE_DAYS=$(( (NOW - LAST) / 86400 ))
if [ "${FORCE:-0}" != 1 ] && [ "$LAST" -gt 0 ] && [ "$AGE_DAYS" -lt "$MAX_AGE_DAYS" ]; then
    exit 0
fi

# Il telefono: il primo iPhone fisico raggiungibile (o quello indicato in DEVICE_ID).
JSON="$STATE/devices.json"
rm -f "$JSON"
xcrun devicectl list devices --json-output "$JSON" >/dev/null 2>&1
UDID=$(python3 - "$JSON" "${DEVICE_ID:-}" <<'PY'
import json, sys
try:
    devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception:
    sys.exit(0)
want = sys.argv[2]
for d in devices:
    hw, conn, props = d.get("hardwareProperties", {}), d.get("connectionProperties", {}), d.get("deviceProperties", {})
    if hw.get("reality") != "physical" or hw.get("platform") != "iOS": continue
    if conn.get("tunnelState") != "connected": continue
    if want and want not in (hw.get("udid"), props.get("name"), d.get("identifier")): continue
    print(hw.get("udid", d.get("identifier")))
    break
PY
)
rm -f "$JSON"

if [ -z "$UDID" ]; then
    log "telefono non raggiungibile (ultima installazione: $AGE_DAYS giorni fa)"
    if [ "$LAST" -gt 0 ] && [ "$AGE_DAYS" -ge "$WARN_AGE_DAYS" ]; then
        TODAY=$(date +%Y%m%d)
        if [ "$(cat "$STATE/last-warning" 2>/dev/null)" != "$TODAY" ]; then
            notify "La firma sta per scadere: sblocca l'iPhone sulla stessa rete Wi-Fi del Mac (o collegalo)."
            echo "$TODAY" > "$STATE/last-warning"
        fi
    fi
    exit 0
fi

log "installazione su $UDID (ultima: $AGE_DAYS giorni fa)"
PREFIX=$(sed -n 's/^BUNDLE_ID_PREFIX *= *//p' "$ROOT/iPhone/Config/Local.xcconfig" | tail -1)
[ -n "$PREFIX" ] || { log "manca BUNDLE_ID_PREFIX in iPhone/Config/Local.xcconfig"; exit 1; }

cd "$ROOT/iPhone" || exit 1
if ! xcodebuild -project DeckBuilderPhone.xcodeproj -scheme DeckBuilderPhone -destination "id=$UDID" \
    -derivedDataPath "$STATE/build" -allowProvisioningUpdates build > "$STATE/build.log" 2>&1; then
    log "compilazione non riuscita: $(grep -m3 'error:' "$STATE/build.log" | tr '\n' ' ')"
    notify "Compilazione dell'app per iPhone non riuscita: vedi ~/Library/Logs/DeckBuilderPhone/reinstall.log"
    exit 1
fi

APP="$STATE/build/Build/Products/Debug-iphoneos/DeckBuilderPhone.app"
if xcrun devicectl device install app --device "$UDID" "$APP" > "$STATE/install.log" 2>&1; then
    echo "$NOW" > "$STATE/last-install"
    log "installata: altri 7 giorni"
else
    log "installazione non riuscita: $(grep -m2 -i 'error\|unable\|could not' "$STATE/install.log" | tr '\n' ' ')"
    exit 1
fi
