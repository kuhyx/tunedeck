#!/bin/bash

# ============================================================================
# check_web_desktop.sh — the web build, served by desktop/bin/tunedeck, in a
# private Xvfb display (NEVER kuhy's live :0).
#
# Runs the real launcher with a scratch HOME (its own state dir, Chrome
# profile and media root, so kuhy's desktop install is untouched), then:
#   - the wrapper answers POST /api/call capabilities with the launch token
#     (youtube_available false only where /etc/hosts blocks YouTube, Q16);
#   - a request without the token is refused;
#   - the app window renders: screenshot saved for inspection.
#
# Usage: scripts/check_web_desktop.sh   (needs build/web: flutter build web)
# Needs: Xvfb, import (ImageMagick), curl, jq, a Chromium-family browser.
# Exit: 0 pass | 1 check failed | 2 setup error.
# ============================================================================

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO
readonly DISPLAY_NUM="${DISPLAY_NUM:-:93}"
readonly OUT="$REPO/build/e2e"
readonly SCRATCH="$REPO/build/web-check-home"
readonly RENDER_WAIT_S="${RENDER_WAIT_S:-15}"
BASE=""
XVFB_PID=""
LAUNCHER_PID=""

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

cleanup() {
    if [[ -n "$LAUNCHER_PID" ]]; then
        pkill -P "$LAUNCHER_PID" 2>/dev/null || true
        kill "$LAUNCHER_PID" 2>/dev/null || true
    fi
    pkill -f -- "--user-data-dir=$SCRATCH/" 2>/dev/null || true
    pkill -f -- "tunedeck_desktop --web-root $REPO/build/web" 2>/dev/null || true
    if [[ -n "$XVFB_PID" ]]; then kill "$XVFB_PID" 2>/dev/null || true; fi
}

# api <token> <method>: POST /api/call; prints "<status> <body>".
api() {
    curl -s -o /dev/stdout -w ' %{http_code}' -X POST "$BASE/api/call" \
        -H 'Content-Type: application/json' ${1:+-H "X-Tunedeck-Token: $1"} \
        -d "{\"method\":\"$2\",\"params\":{}}"
}

main() {
    [[ -f "$REPO/build/web/index.html" ]] || {
        echo "error: no build/web; run flutter build web" >&2
        exit 2
    }
    mkdir -p "$OUT" "$SCRATCH"
    trap cleanup EXIT
    Xvfb "$DISPLAY_NUM" -screen 0 1280x900x24 -nolisten tcp &
    XVFB_PID=$!
    sleep 1
    HOME="$SCRATCH" XDG_STATE_HOME="$SCRATCH/state" DISPLAY="$DISPLAY_NUM" \
        TUNEDECK_BROWSER="${TUNEDECK_BROWSER:-/usr/bin/chromium}" \
        "$REPO/desktop/bin/tunedeck" >"$OUT/launcher.log" 2>&1 &
    LAUNCHER_PID=$!
    local url_file="$SCRATCH/state/tunedeck/url" tries=0
    while [[ ! -s "$url_file" ]] && ((tries++ < 50)); do sleep 0.2; done
    [[ -s "$url_file" ]] || fail "wrapper never wrote its URL ($(tail -3 "$OUT/launcher.log"))"
    local url token answer
    url="$(<"$url_file")"
    token="${url#*#token=}"
    BASE="${url%%/#*}"
    answer="$(api "$token" capabilities)"
    [[ "$answer" == *" 200" ]] || fail "capabilities: $answer"
    local want=true
    if getent ahosts www.youtube.com | grep -qE '^(0\.0\.0\.0|::) '; then want=false; fi
    jq -e --argjson want "$want" '.youtube_available == $want' >/dev/null <<<"${answer% *}" \
        || fail "youtube_available must be $want here: $answer"
    answer="$(api "" capabilities)"
    [[ "$answer" != *" 200" ]] || fail "API answered without the token"
    sleep "$RENDER_WAIT_S"
    DISPLAY="$DISPLAY_NUM" import -window root "$OUT/web_desktop.png"
    echo "web: $BASE serves build/web; capabilities ok, tokenless call refused;" \
        "screenshot $OUT/web_desktop.png"
    echo "PASS: web"
}

main "$@"
