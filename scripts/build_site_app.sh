#!/bin/bash
# Builds the public browser version into build/site (~/src/utils/site_app).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
flutter build web --release --no-wasm-dry-run --csp --no-web-resources-cdn --no-source-maps \
    --base-href "${SITE_BASE:-/apps/tunedeck/}" --dart-define=SITE_APP=true \
    -o build/site

# Only the public build is rewritten: the desktop wrapper keeps its name, and
# this build plays the visitor's own files, not YouTube.
sed -i \
    -e 's|<title>tunedeck</title>|<title>tunedeck: a player for your own audio files</title>|' \
    -e 's|Own YouTube Music / podcast player\.|Play your own audio files, with a queue, playlists and lyrics. Everything stays in your browser.|' \
    -e 's|#0175C2|#211D1B|g' \
    build/site/index.html build/site/manifest.json

# --no-source-maps still ships flutter.js.map, and the publisher refuses maps.
find build/site -name '*.map' -delete
