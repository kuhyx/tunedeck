#!/bin/bash

# ============================================================================
# check_android_faults.sh — expected failures stay quiet, real ones report.
#
# Drives the installed DEBUG app (the self-test bridge) on a device: each case
# forces or opens one failure, then compares the app's report outbox
# (files/diagnostics/outbox, where every report waits for upload) before and
# after. Run it on a slot build of the debug APK (TUNEDECK_PKG=com.kuhy.slotN)
# with the app open on a virtual display (phone_vd.sh start), never the real
# screen.
#
#   c9 <vid>     positive control: an unexpected core failure on <vid> files
#                exactly one report; the same failure again files none
#   c2 <vid>     every stream of <vid> is refused (HTTP 403): the player shows
#                the error, moves to the next track, no report
#   c3           history runs logged in against a song with no
#                playbackTracking: it plays, no ping, no report
#   c4 <id>      the artist page of a dead channel id: no crash, no report
#   c5 <vid>     a scheduled live event (or, with INJECT=1, yt-dlp's text for
#                one forced on <vid>): skipped, no report
#   c6 <vid>     a removed video: skipped to the next track, no report
#   c7 <vid>     no connection to YouTube (yt-dlp's "Failed to establish a new
#                connection" on <vid>): the player holds on <vid>, paused, error
#                shown, no skip, no report; PLAY once the fault is gone plays it
#   c8 <id>      a channel whose tab needs a login, logged out: no report
#   outbox       list the outbox (name + error line)
#
# Each case plays [<vid>, NEXT_ID] so "moves to the next track" is visible.
# Usage: TUNEDECK_PKG=com.kuhy.slot2 ANDROID_SERIAL=<serial> \
#          scripts/check_android_faults.sh <case> [id]
# Exit: 0 pass | 1 check failed | 2 usage/setup error.
# ============================================================================

set -euo pipefail

readonly NEXT_ID="${NEXT_ID:-kJQP7kiw5Fk}"
readonly OUTBOX="files/diagnostics/outbox"
export POLL_S="${POLL_S:-40}"

# shellcheck source=scripts/lib_selftest.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib_selftest.sh"

ui() { selftest "$1" "${2:-"{}"}" "ui_$1" false true; }
fault() { selftest "$1" "$2" "$1"; }

# Reports waiting in the outbox, one name per line.
reports() {
    adb_ shell run-as "$PKG" ls "$OUTBOX" 2>/dev/null \
        | grep -v -e '^recent\.json$' -e '\.part$' || true
}
count() { reports | grep -c . || true; }

# Each report as "<signature> <where>: <error text>", for the log.
outbox() {
    local name body
    for name in $(reports); do
        body="$(adb_ shell run-as "$PKG" cat "$OUTBOX/$name")"
        printf '%s %s: %s\n' "$(sed -n 's/^signature: //p' <<<"$body" | head -1)" \
            "$(sed -n 's/^- where: //p' <<<"$body" | head -1)" \
            "$(sed -n '/^~~~text/{n;p;q}' <<<"$body")"
    done
}

# unchanged <before>: no new report since <before>.
unchanged() {
    local after
    sleep 3 # reports are written asynchronously
    after="$(count)"
    ((after == $1)) || fail "outbox grew $1 -> $after: $(outbox | tail -n $((after - $1)))"
    echo "outbox unchanged ($after)"
}

# wait_on <video_id> <seconds>: until the player plays <video_id>.
wait_on() {
    local vid="$1" limit="$2" waited=0 state
    while ((waited < limit)); do
        state="$(ui state)"
        if jq -e --arg v "$vid" '.video_id == $v and .playing and .position_ms > 0' \
            >/dev/null <<<"$state"; then
            printf '%s\n' "$state"
            return 0
        fi
        sleep 2
        waited=$((waited + 2))
    done
    fail "not playing $vid after ${limit}s: $state"
}

# skipped <vid>: play [<vid>, NEXT_ID]; it must land on NEXT_ID, error shown.
skipped() {
    local vid="$1" state shown
    shown="$(ui state | jq '.errors | length')"
    ui play_youtube "$(jq -nc --arg a "$vid" --arg b "$NEXT_ID" '{video_ids: [$a, $b]}')" >/dev/null
    state="$(wait_on "$NEXT_ID" 60)"
    jq -e --argjson n "$shown" '.errors | length > $n' >/dev/null <<<"$state" \
        || fail "no new error shown for $vid: $state"
    echo "skipped $vid -> $NEXT_ID; shown: $(jq -c '.errors[-1][0:160]' <<<"$state")"
    ui pause >/dev/null
}

case_c9() {
    local vid="$1" before tag after
    tag="c9-$(date +%s)"
    before="$(count)"
    fault fault_raise "$(jq -nc --arg v "$vid" --arg m "selftest unexpected $tag" \
        '{method: "extract_audio", video_id: $v, code: "internal", message: $m}')" >/dev/null
    ui play_youtube "$(jq -nc --arg v "$vid" '{video_id: $v}')" >/dev/null
    sleep 8
    after="$(count)"
    ((after == before + 1)) || fail "wanted one new report, outbox $before -> $after"
    outbox | grep -q "$tag" || fail "the new report is not this failure: $(outbox | tail -1)"
    echo "one report: $(outbox | grep "$tag")"
    ui play_youtube "$(jq -nc --arg v "$vid" '{video_id: $v}')" >/dev/null
    sleep 8
    fault fault_raise '{"method": ""}' >/dev/null
    unchanged "$after"
}

case_c2() {
    local before
    before="$(count)"
    fault fault_stream "$(jq -nc --arg v "$1" '{video_id: $v}')" >/dev/null
    skipped "$1"
    fault fault_stream '{"video_id": ""}' >/dev/null
    unchanged "$before"
}

case_c3() {
    local before state
    before="$(count)"
    fault fault_history_untracked '{"on": true}' >/dev/null
    ui play_youtube "$(jq -nc --arg v "$NEXT_ID" '{video_id: $v}')" >/dev/null
    wait_on "$NEXT_ID" 60 >/dev/null
    sleep 38 # history is sent after 30 s of play
    state="$(fault fault_history_untracked '{"on": false}')"
    jq -e --arg v "$NEXT_ID" '.result.songs | index($v)' >/dev/null <<<"$state" \
        || fail "history never ran for $NEXT_ID: $state"
    jq -e '.result.pings == []' >/dev/null <<<"$state" || fail "untracked song pinged: $state"
    echo "played; history asked for $(jq -c .result.songs <<<"$state"), no ping"
    ui pause >/dev/null
    unchanged "$before"
}

# open_page <command> <key> <id>: open the page, give it time to load.
open_page() {
    local before
    before="$(count)"
    ui "$1" "$(jq -nc --arg k "$2" --arg v "$3" '{($k): $v}')" >/dev/null
    sleep 12
    adb_ shell pidof "$PKG" >/dev/null || fail "$PKG died on $1 $3"
    echo "$1 $3: app alive"
    unchanged "$before"
}

case_c5() {
    local before
    before="$(count)"
    if [[ ${INJECT:-0} == 1 ]]; then
        fault fault_raise "$(jq -nc --arg v "$1" \
            --arg m "ERROR: [youtube] $1: This live event will begin in 3 hours." \
            '{method: "extract_audio", video_id: $v, code: "extract_failed", message: $m}')" >/dev/null
    fi
    skipped "$1"
    fault fault_raise '{"method": ""}' >/dev/null
    unchanged "$before"
}

case_c6() {
    local before
    before="$(count)"
    skipped "$1"
    unchanged "$before"
}

case_c7() {
    local vid="$1" before state shown
    before="$(count)"
    shown="$(ui state | jq '.errors | length')"
    fault fault_raise "$(jq -nc --arg v "$vid" \
        --arg m "ERROR: [youtube] $vid: Unable to download API page: HTTPSConnection(host='www.youtube.com', port=443): Failed to establish a new connection" \
        '{method: "extract_audio", video_id: $v, code: "network", message: $m}')" >/dev/null
    ui play_youtube "$(jq -nc --arg a "$vid" --arg b "$NEXT_ID" '{video_ids: [$a, $b]}')" >/dev/null
    sleep 25 # the open is retried once, then held
    state="$(ui state)"
    jq -e --arg v "$vid" --argjson n "$shown" \
        '.video_id == $v and (.playing | not) and (.errors | length > $n)' \
        >/dev/null <<<"$state" || fail "not held on $vid with the error shown: $state"
    echo "held on $vid; shown: $(jq -c '.errors[-1][0:160]' <<<"$state")"
    unchanged "$before"
    fault fault_raise '{"method": ""}' >/dev/null
    ui play >/dev/null
    wait_on "$vid" 60 >/dev/null
    echo "PLAY after the fault is gone plays $vid"
    ui pause >/dev/null
    unchanged "$before"
}

main() {
    local case="${1:-}" id="${2:-}"
    require_tools
    case "$case" in
        c9 | c2 | c5 | c6 | c7) [[ -n $id ]] || fail "usage: $0 $case <video_id>"; "case_$case" "$id" ;;
        c3) case_c3 ;;
        c4) open_page open_artist artist_id "${id:-UCjdOnSjVvi7OA-rrMWOXRFA}" ;;
        c8) open_page open_channel channel_id "${id:-UChl-XKVVBAzoEVsnbOfpcqw}" ;;
        outbox) echo "count: $(count)"; outbox ;;
        *) echo "usage: $0 c2|c3|c4|c5|c6|c7|c8|c9|outbox [id]" >&2; exit 2 ;;
    esac
    echo "PASS $case"
}

main "$@"
