#!/bin/sh
# In CI: mette il certificato dei secret in un portachiavi temporaneo e passa a build-app.sh quale usare.
# Non stampare mai il certificato, la password o il nome dell'identità (contiene l'email).
set -eu

if [ -z "${MAC_CERT_P12:-}" ]; then
    if [ -n "${REQUIRE_SIGNATURE:-}" ]; then
        echo "::error::Secret MAC_CERT_P12 assente: una release ad hoc bloccherebbe gli aggiornamenti."
        exit 1
    fi
    echo "::warning::Secret MAC_CERT_P12 assente: firma ad hoc, chi aggiorna dovrà ridare i permessi."
    exit 0
fi

keychain="$RUNNER_TEMP/firma.keychain-db"
password=$(uuidgen)
certificate="$RUNNER_TEMP/firma.p12"
trap 'rm -f "$certificate"' EXIT

security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
printf %s "$MAC_CERT_P12" | base64 --decode > "$certificate"
security import "$certificate" -k "$keychain" -P "$MAC_CERT_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" login.keychain-db

identity=$(security find-identity -v -p codesigning "$keychain" | awk '/Apple Development/ {print $2; exit}')
if [ -z "$identity" ]; then
    echo "::error::Nessuna identità valida nel certificato (scaduto, o esportato senza chiave privata?)."
    exit 1
fi
echo "SIGN_IDENTITY=$identity" >> "$GITHUB_ENV"
