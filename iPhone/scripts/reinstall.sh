#!/bin/bash
# Reinstalla l'app sull'iPhone prima che scada la firma gratuita (7 giorni).
#
# Si lancia a mano (FORCE=1 forza la reinstallazione) o ogni poche ore dall'agente di sistema creato da
# install-agent.sh. Reinstalla solo se la firma installata ha più di MAX_AGE_DAYS giorni; se in quel momento
# il telefono non è raggiungibile (spento, bloccato, fuori rete) riprova alla prossima esecuzione e, con la firma
# ormai vicina alla scadenza, manda una notifica.
#
# Capita che il telefono risponda in rete ma Xcode lo dia «unavailable»: i suoi servizi sul Mac (CoreDeviceService e
# remotepairingd) sono rimasti bloccati. In quel caso lo script li chiude (ripartono da soli) e riprova una volta.
# Non lo fa mentre è in corso un'altra compilazione con xcodebuild.
#
# Prima di compilare mette da parte i profili di firma di quest'app salvati sul Mac: finché ne trova uno valido Xcode lo
# riusa, e reinstallare non sposterebbe la scadenza. Se la compilazione non riesce li rimette dov'erano.
#
# Quando qualcosa non va (telefono non trovato vicino alla scadenza, compilazione o installazione non riuscite)
# arriva una notifica con il pulsante «Riprova», che rilancia lo script con FORCE=1. Le notifiche vengono dalla
# piccola app notifier/ (compilata qui la prima volta); al primo avviso vanno autorizzate in Impostazioni di Sistema
# ▸ Notifiche ▸ «Deck Builder per iPhone», meglio con stile «Avvisi» così restano a schermo finché non rispondi.
#
# Lanciato da un terminale dice lì com'è andata ed esce con un errore se l'app non è stata installata.
#
# Con più iPhone abbinati al Mac serve DEVICE_ID (UDID o nome), di norma in iPhone/Config/Local.xcconfig: lo script non
# sceglie da solo.
#
# Variabili: DEVICE_ID (vince su quello di Local.xcconfig), MAX_AGE_DAYS (4), WARN_AGE_DAYS (5),
# FORCE=1 (reinstalla subito), TEST_NOTIFY=1 (manda una notifica di prova ed esce).
set -u
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STATE="$HOME/Library/Application Support/DeckBuilderPhone"
LOG="$HOME/Library/Logs/DeckBuilderPhone/reinstall.log"
MAX_AGE_DAYS="${MAX_AGE_DAYS:-4}"
WARN_AGE_DAYS="${WARN_AGE_DAYS:-5}"
mkdir -p "$STATE" "$(dirname "$LOG")"

SCRIPT="$ROOT/iPhone/scripts/reinstall.sh"
PREFIX=$(sed -n 's/^BUNDLE_ID_PREFIX *= *//p' "$ROOT/iPhone/Config/Local.xcconfig" 2>/dev/null | tail -1)
[ -n "$PREFIX" ] || { echo "manca BUNDLE_ID_PREFIX in iPhone/Config/Local.xcconfig" >&2; exit 1; }

DEVICE_ID="${DEVICE_ID:-$(sed -n 's/^DEVICE_ID *= *//p' "$ROOT/iPhone/Config/Local.xcconfig" | tail -1 | sed 's/ *$//')}"

# Lanciato a mano da un terminale: l'esito va detto anche lì, non solo nel log.
BY_HAND=0
[ -t 1 ] && BY_HAND=1
say() { if [ "$BY_HAND" = 1 ]; then echo "$*"; fi; }
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; say "$*"; }

# Una data (CreationDate o ExpirationDate) del profilo di firma dentro l'app, in secondi; niente se non si legge.
profile_date() {
    local value
    value=$(security cms -D -i "$1/embedded.mobileprovision" 2>/dev/null | plutil -extract "$2" raw -o - - 2>/dev/null) \
        && date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$value" +%s 2>/dev/null
}

# Dove Xcode tiene i profili (la seconda cartella è quella delle versioni vecchie) e dove si mettono da parte.
PROFILE_DIRS=("$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles")
ASIDE="$STATE/old-profiles"

# Mette da parte i profili di quest'app, e solo i suoi: l'identificativo nel profilo è «<team>.<bundle id>».
set_profiles_aside() {
    local index file id
    for index in 0 1; do
        for file in "${PROFILE_DIRS[$index]}"/*.mobileprovision; do
            [ -f "$file" ] || continue
            id=$(security cms -D -i "$file" 2>/dev/null \
                | plutil -extract Entitlements.application-identifier raw -o - - 2>/dev/null) || continue
            [ "${id#*.}" = "$PREFIX.deckbuilder" ] || continue
            mkdir -p "$ASIDE/$index" && mv -f "$file" "$ASIDE/$index/"
        done
    done
}

# Li rimette al loro posto (compilazione non riuscita o script interrotto).
restore_profiles() {
    local index file
    for index in 0 1; do
        for file in "$ASIDE/$index"/*.mobileprovision; do
            [ -f "$file" ] && mv -f "$file" "${PROFILE_DIRS[$index]}/"
        done
    done
    rm -rf "$ASIDE"
}

# Notifica con il pulsante «Riprova» (con --info solo informativa). Compila l'app di supporto se manca o se il
# sorgente è cambiato.
notify() {
    local text="$1" mode="${2:-}" app="$STATE/Notifier.app" source="$ROOT/iPhone/scripts/notifier/main.swift"
    local args=(--title "Deck Builder per iPhone" --body "$text")
    # Il comando passa da /bin/sh -c: gli apostrofi del percorso si chiudono e si riaprono, così non lo rompono.
    local apostrophe="'" quote="'\\''" quoted
    quoted="${SCRIPT//$apostrophe/$quote}"
    [ "$mode" = "--info" ] || args+=(--command "FORCE=1 /bin/bash '$quoted'")
    if [ ! -d "$app" ] || [ "$source" -nt "$app/Contents/MacOS/Notifier" ]; then
        "$ROOT/iPhone/scripts/notifier/build.sh" "$STATE" "$PREFIX.deckbuilder.notifier" >> "$LOG" 2>&1 \
            || { log "app delle notifiche non compilata"; return 1; }
    fi
    # Senza le variabili di questo script: l'app le passerebbe al comando del pulsante.
    env -u TEST_NOTIFY -u FORCE open -g -n "$app" --stdout "$LOG" --stderr "$LOG" --args "${args[@]}"
}

# Una notifica al giorno per ogni tipo di problema, per non ripeterla a ogni tentativo automatico.
# Dopo un «Riprova» (FORCE=1) invece si avvisa sempre, così il risultato si vede.
notify_daily() {
    local key="$1" message="$2" today
    today=$(date +%Y%m%d)
    if [ "${FORCE:-0}" = 1 ] || [ "$(cat "$STATE/last-notified-$key" 2>/dev/null)" != "$today" ]; then
        notify "$message" && echo "$today" > "$STATE/last-notified-$key"
    fi
}

if [ "${TEST_NOTIFY:-0}" = 1 ]; then
    notify "Prova: premi «Riprova» per rilanciare la reinstallazione dell'app."
    exit 0
fi

# Una sola esecuzione per volta.
LOCK="$STATE/lock"
if ! mkdir "$LOCK" 2>/dev/null; then
    # Un blocco rimasto da più di un'ora è di un'esecuzione interrotta.
    if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +60 2>/dev/null)" ]; then rmdir "$LOCK"; mkdir "$LOCK" || exit 0; else say "un'altra reinstallazione è in corso"; exit "$BY_HAND"; fi
fi
trap 'restore_profiles; rmdir "$LOCK"' EXIT

NOW=$(date +%s)
LAST=$(cat "$STATE/last-install" 2>/dev/null || echo 0)
# Un file rovinato (non un numero) vale «mai installata»: si reinstalla invece di fermarsi sul confronto.
case "$LAST" in ''|*[!0-9]*) LAST=0 ;; esac
case "$MAX_AGE_DAYS" in ''|*[!0-9]*) MAX_AGE_DAYS=4 ;; esac
case "$WARN_AGE_DAYS" in ''|*[!0-9]*) WARN_AGE_DAYS=5 ;; esac
AGE_DAYS=$(( (NOW - LAST) / 86400 ))
if [ "${FORCE:-0}" != 1 ] && [ "$LAST" -gt 0 ] && [ "$AGE_DAYS" -lt "$MAX_AGE_DAYS" ]; then
    say "firma di $AGE_DAYS giorni fa, si rinnova dopo $MAX_AGE_DAYS: niente da fare (FORCE=1 reinstalla subito)"
    exit 0
fi

# Si installa quello che c'è nella cartella: il log dice cosa, per non scambiarlo con l'ultima versione pubblicata.
log "sorgenti: ramo $(git -C "$ROOT" branch --show-current 2>/dev/null), commit $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null)$([ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ] && echo ', con modifiche non committate')"

# Il telefono: l'iPhone fisico abbinato, o quello indicato in DEVICE_ID se ce n'è più di uno. A riposo risulta «disconnected»
# anche se è sulla rete: la raggiungibilità si verifica subito dopo, aprendo il collegamento.
JSON="$STATE/devices.json"
rm -f "$JSON"
xcrun devicectl list devices --json-output "$JSON" >/dev/null 2>&1
FOUND=$(python3 - "$JSON" "$DEVICE_ID" <<'PY'
import json, sys
try:
    devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception:
    sys.exit(0)
want = sys.argv[2]
for d in devices:
    hw, conn, props = d.get("hardwareProperties", {}), d.get("connectionProperties", {}), d.get("deviceProperties", {})
    if hw.get("reality") != "physical" or hw.get("platform") != "iOS": continue
    if conn.get("pairingState") != "paired": continue
    if props.get("developerModeStatus") not in (None, "enabled"): continue
    if want and want not in (hw.get("udid"), props.get("name"), d.get("identifier")): continue
    print(hw.get("udid", d.get("identifier")), props.get("name", ""), sep="\t")
PY
)
rm -f "$JSON"
if [ "$(printf '%s\n' "$FOUND" | wc -l)" -gt 1 ]; then
    log "più iPhone abbinati, non so quale usare: scrivi DEVICE_ID = <UDID> in iPhone/Config/Local.xcconfig"
    say "$FOUND"
    notify_daily device "Ci sono più iPhone abbinati al Mac: indica quale usare con DEVICE_ID in iPhone/Config/Local.xcconfig, poi premi Riprova."
    exit 1
fi
IFS=$'\t' read -r UDID NAME <<< "$FOUND"
# Il nome sulla rete (mDNS): «iPhone di Anna» risponde a iPhone-di-Anna.local.
HOST="$(printf '%s' "$NAME" | tr ' ' '-' | tr -cd '[:alnum:]-').local"

# Compila e installa. Restituisce 0 se è andata, 1 se qualcosa è rotto (già notificato), 2 se il telefono non si
# raggiunge.
attempt() {
    local details
    [ -n "$UDID" ] || return 2
    # Il telefono deve rispondere (acceso, sbloccato o in carica, sulla stessa rete): altrimenti non si compila nemmeno.
    # «devicectl» esce con 0 anche quando lo dà per «unavailable»: si guarda anche cosa scrive.
    details=$(xcrun devicectl device info details --device "$UDID" --timeout 25 2>/dev/null) || return 2
    case "$details" in *"Device State: unavailable"*) return 2 ;; esac

    log "installazione su $UDID (ultima: $AGE_DAYS giorni fa)"
    cd "$ROOT/iPhone" || return 1
    set_profiles_aside
    if ! xcodebuild -project DeckBuilderPhone.xcodeproj -scheme DeckBuilderPhone -destination "id=$UDID" \
        -destination-timeout 20 -derivedDataPath "$STATE/build" -allowProvisioningUpdates build \
        > "$STATE/build.log" 2>&1; then
        restore_profiles
        # Se xcodebuild non vede il telefono non è la compilazione a essere rotta: è il telefono a non rispondere.
        grep -q -E "Timed out waiting for all destinations|Browsing on the local area network|Unable to find a destination matching" "$STATE/build.log" \
            && return 2
        if grep -q "error: No Accounts" "$STATE/build.log"; then
            log "in Xcode manca l'Apple ID: aggiungilo in Xcode ▸ Settings ▸ Accounts"
            notify_daily account "In Xcode manca l'Apple ID e l'app non si può firmare: accedi in Xcode ▸ Settings ▸ Accounts, poi premi Riprova."
            return 1
        fi
        log "compilazione non riuscita: $(grep -m3 'error:' "$STATE/build.log" | tr '\n' ' ')"
        notify_daily build "Compilazione dell'app per iPhone non riuscita (dettagli in ~/Library/Logs/DeckBuilderPhone). Premi Riprova per ritentare."
        return 1
    fi
    # C'è un profilo nuovo: quelli vecchi non servono più.
    rm -rf "$ASIDE"

    APP="$STATE/build/Build/Products/Debug-iphoneos/DeckBuilderPhone.app"
    if xcrun devicectl device install app --device "$UDID" "$APP" > "$STATE/install.log" 2>&1; then
        # La firma vale 7 giorni da quando è nato il profilo, non dall'installazione: Xcode può riusare un profilo di giorni
        # prima. Si segna quindi la data del profilo, da cui dipendono i tentativi successivi e gli avvisi.
        CREATED=$(profile_date "$APP" CreationDate)
        echo "${CREATED:-$NOW}" > "$STATE/last-install"
        EXPIRES=$(profile_date "$APP" ExpirationDate)
        UNTIL="${EXPIRES:+, valida fino al $(date -r "$EXPIRES" '+%d/%m alle %H:%M')}"
        log "installata$UNTIL"
        # Dopo un «Riprova» si conferma che è andata a buon fine.
        [ "${FORCE:-0}" = 1 ] && notify "App installata sull'iPhone$UNTIL." --info
        return 0
    fi
    # Il collegamento caduto a metà vale come telefono non raggiungibile.
    grep -q -E "kAMDRemoteConnectError|not currently reachable|CoreDeviceError error (1011|3002)" "$STATE/install.log" \
        && return 2
    log "installazione non riuscita: $(grep -m2 -i 'error\|unable\|could not' "$STATE/install.log" | tr '\n' ' ')"
    notify_daily install "Installazione sull'iPhone non riuscita: sbloccalo e tienilo vicino al Mac, poi premi Riprova."
    return 1
}

# Sblocca i servizi di Xcode per i dispositivi, solo se il telefono in rete c'è. Restituisce 1 se non si è fatto.
restart_services() {
    [ -n "$UDID" ] && ping -c 2 -t 5 "$HOST" >/dev/null 2>&1 || return 1
    if pgrep -x xcodebuild >/dev/null 2>&1; then
        log "l'iPhone risponde in rete ma Xcode non lo raggiunge: non riavvio i servizi, c'è una compilazione in corso"
        return 1
    fi
    log "l'iPhone risponde in rete ma Xcode non lo raggiunge: riavvio CoreDeviceService e remotepairingd"
    pkill -u "$(id -u)" -x CoreDeviceService
    pkill -u "$(id -u)" -x remotepairingd
    sleep "${SERVICES_WAIT:-15}"
}

attempt
RESULT=$?
if [ "$RESULT" = 2 ] && restart_services; then
    attempt
    RESULT=$?
    # Subito dopo il riavvio il primo collegamento può cadere: un ultimo tentativo.
    if [ "$RESULT" = 2 ]; then
        sleep "${SERVICES_WAIT:-15}"
        attempt
        RESULT=$?
    fi
fi

if [ "$RESULT" = 2 ]; then
    log "telefono non raggiungibile (ultima installazione: $AGE_DAYS giorni fa)"
    if [ "${FORCE:-0}" = 1 ] || { [ "$LAST" -gt 0 ] && [ "$AGE_DAYS" -ge "$WARN_AGE_DAYS" ]; }; then
        notify_daily unreachable "La firma sta per scadere e l'iPhone non si trova: sbloccalo sulla stessa rete Wi-Fi del Mac (o collegalo), poi premi Riprova."
    fi
    say "NON installata: sblocca l'iPhone e tienilo sulla stessa rete Wi-Fi, o collega il cavo, e riprova"
    # Per l'agente un telefono lontano è normale; a mano invece è un tentativo fallito.
    exit "$BY_HAND"
fi
[ "$RESULT" = 0 ] || say "NON installata: dettagli in $STATE (build.log, install.log)"
exit "$RESULT"
