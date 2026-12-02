#!/bin/bash
# Crea (o con --remove toglie) l'agente di sistema che lancia reinstall.sh ogni 6 ore, finché sei collegato.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PREFIX=$(sed -n 's/^BUNDLE_ID_PREFIX *= *//p' "$ROOT/iPhone/Config/Local.xcconfig" | tail -1)
[ -n "$PREFIX" ] || { echo "Manca BUNDLE_ID_PREFIX in iPhone/Config/Local.xcconfig" >&2; exit 1; }
LABEL="$PREFIX.deckbuilder.reinstall"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"

launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
if [ "${1:-}" = "--remove" ]; then
    rm -f "$PLIST"
    echo "Agente rimosso."
    exit 0
fi

mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs/DeckBuilderPhone"
cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$ROOT/iPhone/scripts/reinstall.sh</string></array>
  <key>StartInterval</key><integer>21600</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/DeckBuilderPhone/agent.log</string>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/DeckBuilderPhone/agent.log</string>
</dict></plist>
PLIST
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "Agente installato: $LABEL (ogni 6 ore e ad ogni accesso). Log: ~/Library/Logs/DeckBuilderPhone/"
