#!/bin/bash
# Carica build/site nel bucket creato da deck-builder-infra. Il sito è pubblico: lo decide l'utente.
set -euo pipefail
cd "$(dirname "$0")/.."
# In CI il nome arriva da un secret; in locale si chiede allo stack.
bucket=${SITE_BUCKET:-$(aws cloudformation describe-stacks --region eu-central-1 --stack-name DeckBuilderStack \
  --query "Stacks[0].Outputs[?OutputKey=='SiteBucket'].OutputValue" --output text)}
[[ -s build/site/index.html ]] || { echo "Manca build/site: esegui npm run build." >&2; exit 1; }
[[ "$bucket" == deckbuilderstack-site* ]] || { echo "Bucket del sito non trovato." >&2; exit 1; }
# `no-cache`: il browser ricontrolla a ogni visita, così una versione nuova arriva subito e mai a metà.
aws s3 sync build/site "s3://$bucket" --region eu-central-1 --delete --cache-control no-cache --exclude sw.js "$@"
# Per ultimo: appena lo vedono, i browser scaricano i file che elenca.
aws s3 cp build/site/sw.js "s3://$bucket/sw.js" --region eu-central-1 --cache-control no-cache --content-type text/javascript
