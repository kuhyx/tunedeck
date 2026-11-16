#!/bin/bash

# ============================================================================
# check_android_e2e.sh — the app's core flows, end to end, on the emulator.
#
# Drives the installed DEBUG app over adb (the emulator reaches YouTube, this
# PC does not): core calls via the debug SelfTestReceiver into the same core
# the UI uses; playback via the running Flutter UI (lib/app/selftest.dart ->
# the real PlayerController and audio_service).
#
#   launch    the app starts and stays up
#   search    search_youtube "me at the zoo" finds VIDEO_ID
#   play      VIDEO_ID plays with the screen OFF (+>=10 s), AudioTrack started,
#             session PLAYING, notification; still foreground when paused
#   download  a YouTube download finishes and is in MediaStore Music/tunedeck/
#   rss       an RSS feed subscribes and its newest episode plays (+>=5 s)
#   login     the login screen loads accounts.google.com without Google's
#             "browser or app may not be secure" block (screenshot saved)
#   login_probe  (not in `all`) made-up identifier: blocked at that step?
#   sponsor / autodl / offline (lib_e2e_features.sh), artist[_ui] / channel
#   / ytsearch / browse (lib_e2e_browse.sh), queue, title_fail / retag (lib_e2e_*.sh): see there
# Usage: scripts/check_android_e2e.sh [<phase>|all]  (a phase < 60 s each)
# Needs: adb, jq. Exit: 0 pass | 1 check failed | 2 usage/setup error.
# ============================================================================

set -euo pipefail

readonly VIDEO_ID="jNQXAC9IVRw"
readonly FEED_URL="${FEED_URL:-https://feeds.simplecast.com/54nAGcIl}"
readonly SHOT_DIR="${SHOT_DIR:-$(dirname "${BASH_SOURCE[0]}")/../build/e2e}"
export POLL_S="${POLL_S:-20}"

# shellcheck source=scripts/lib_selftest.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib_selftest.sh"
# shellcheck source=scripts/lib_e2e_features.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib_e2e_features.sh"

# ui <command> [params-json]: one command to the running Flutter UI.
ui() {
    local params="${2:-}"
    selftest "$1" "${params:-"{}"}" "ui_$1" false true
}

# wait_playing <seconds>: poll the player until it plays with a moving
# playhead; prints the state JSON.
wait_playing() {
    local limit="$1" waited=0 state
    while ((waited < limit)); do
        state="$(ui state)"
        if jq -e '.playing and .processing == "ready" and .position_ms > 0' \
            >/dev/null <<<"$state"; then
            printf '%s\n' "$state"
            return 0
        fi
        sleep 1
        waited=$((waited + 1))
    done
    fail "not playing after ${limit}s: $state"
}

# advanced <before-json> <after-json> <min-ms>
advanced() {
    local delta
    delta=$(($(jq .position_ms <<<"$2") - $(jq .position_ms <<<"$1")))
    ((delta >= $3)) || fail "playhead moved ${delta} ms, wanted >= $3 ms"
    jq -e .playing >/dev/null <<<"$2" || fail "stopped playing: $2"
    echo "$delta"
}

# foreground: screen on, app activity on top (singleTop: no-op if it is).
# Without it the UI self-test would talk to a headless engine.
foreground() {
    adb_ shell input -d 0 keyevent 224
    adb_ shell am start -W -n "$PKG/.MainActivity" >/dev/null
}

phase_launch() {
    foreground
    sleep 3
    adb_ shell pidof "$PKG" >/dev/null || fail "$PKG is not running"
    ui state >/dev/null
    echo "launch: running, UI self-test channel answers"
}

phase_search() {
    local report
    report="$(selftest search_youtube '{"query":"me at the zoo"}' e2e_search)"
    no_error "$report" search_youtube
    jq -e --arg id "$VIDEO_ID" '[.result.items[].video_id] | index($id)' \
        >/dev/null <<<"$report" || fail "search did not find $VIDEO_ID"
    echo "search: $(jq '.result.items | length' <<<"$report") results incl. $VIDEO_ID"
}

phase_play() {
    local before after uid delta
    foreground
    ui play_youtube "{\"video_id\":\"$VIDEO_ID\"}" >/dev/null
    before="$(wait_playing 25)"
    adb_ shell input -d 0 keyevent 223 # screen off
    sleep 11
    after="$(ui state)"
    delta="$(advanced "$before" "$after" 10000)"
    uid="$(adb_ shell dumpsys package "$PKG" | sed -n 's/.*appId=\([0-9]*\).*/\1/p' | head -1)"
    adb_ shell dumpsys audio | grep -E "u/pid:${uid}/.*state:started" >/dev/null \
        || fail "no started AudioTrack for uid $uid"
    adb_ shell dumpsys media_session | grep -A12 "package=$PKG" \
        | grep -q "state=PlaybackState {state=PLAYING(3)" || fail "media session not PLAYING"
    adb_ shell dumpsys notification --noredact | grep -E "pkg=$PKG" \
        | grep -q "com.kuhy.tunedeck.playback" || fail "no media notification"
    ui pause >/dev/null
    # Paused, the service must stay foreground: Android 12+ will not let a
    # background app restart it when the user resumes from the notification.
    adb_ shell dumpsys activity services "$PKG" | grep -q "isForeground=true" \
        || fail "audio service left the foreground on pause"
    adb_ shell input -d 0 keyevent 224
    echo "play: screen off +${delta} ms, AudioTrack started, session PLAYING," \
        "notification present, still foreground when paused; from $(jq -r .source <<<"$after")"
}

phase_download() {
    local job state waited=0 rows size
    job="$(selftest download_start "{\"source\":\"youtube\",\"video_id\":\"$VIDEO_ID\"}" e2e_dl)"
    no_error "$job" download_start
    job="$(jq -r .result.job_id <<<"$job")"
    while :; do
        state="$(selftest download_status "{\"job_id\":\"$job\"}" e2e_dl_status)"
        case "$(jq -r .result.state <<<"$state")" in
            done) break ;;
            failed) fail "download failed: $(jq -c .result <<<"$state")" ;;
        esac
        ((waited++ < 30)) || fail "download not done: $(jq -c .result <<<"$state")"
        sleep 1
    done
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        rows="$(adb_ shell content query --uri content://media/external/audio/media \
            --projection _display_name:relative_path:_size \
            --where "\"relative_path='Music/tunedeck/'\"" 2>/dev/null | grep "$VIDEO_ID" || true)"
        [[ -n "$rows" ]] && break
        sleep 1
    done
    [[ -n "$rows" ]] || fail "no MediaStore row for $VIDEO_ID under Music/tunedeck/"
    # Exported once per path, so a rerun finds the first run's copy: it must
    # still be byte-for-byte the size of the app-private file.
    size="$(adb_ shell run-as "$PKG" stat -c %s "$(jq -r .result.path <<<"$state")")"
    grep -q "_size=${size}\b" <<<"$rows" || fail "MediaStore copy size != $size: $rows"
    echo "download: $(jq -r .result.path <<<"$state") -> MediaStore: $rows"
}

phase_rss() {
    local report before after delta
    report="$(selftest rss_subscribe "{\"feed_url\":\"$FEED_URL\"}" e2e_rss)"
    no_error "$report" rss_subscribe
    foreground
    ui play_episode "{\"feed_url\":\"$FEED_URL\"}" >/dev/null
    before="$(wait_playing 25)"
    sleep 6
    after="$(ui state)"
    delta="$(advanced "$before" "$after" 5000)"
    ui pause >/dev/null
    echo "rss: '$(jq -r .result.feed.title <<<"$report")' episode" \
        "'$(jq -r .title <<<"$after")' played +${delta} ms"
}

# ui_dump: the accessibility tree (Flutter + WebView nodes), one node per line.
ui_dump() {
    adb_ shell uiautomator dump /sdcard/tunedeck_ui.xml >/dev/null 2>&1 || true
    adb_ shell cat /sdcard/tunedeck_ui.xml 2>/dev/null | tr '>' '\n'
    adb_ shell rm -f /sdcard/tunedeck_ui.xml
}

# node_bounds <regex>: "x1 y1 x2 y2" of the first dumped node matching
# <regex>. Polls up to 15 s: a WebView publishes its nodes once the page is up.
node_bounds() {
    local bounds="" tries=0
    while [[ -z "$bounds" ]] && ((tries++ < 15)); do
        bounds="$( (ui_dump | grep -E "$1" || true) | head -1 \
            | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p')"
        [[ -n "$bounds" ]] || sleep 1
    done
    [[ -n "$bounds" ]] || fail "no on-screen node matching '$1'"
    echo "$bounds"
}

# open_login_page: the app's LoginScreen, with Google's form on screen.
open_login_page() {
    local report
    mkdir -p "$SHOT_DIR"
    foreground
    report="$(ui open_login)"
    jq -e '.error' >/dev/null <<<"$report" && fail "open_login: $report"
    node_bounds 'class="android.widget.EditText"'
}

# finish_login <shot>: screenshot + dump, then pop the route (BACK could
# close the app instead); prints the dump.
finish_login() {
    adb_ exec-out screencap -p >"$1"
    ui_dump
    ui close_route >/dev/null
}

phase_login() {
    local dump shot="$SHOT_DIR/login.png"
    open_login_page >/dev/null
    dump="$(finish_login "$shot")"
    if grep -qi "may not be secure" <<<"$dump"; then
        fail "Google blocked the WebView: 'browser or app may not be secure' ($shot)"
    fi
    grep -q 'text="Sign in"' <<<"$dump" || fail "no Google sign-in form (see $shot)"
    echo "login: accounts.google.com sign-in form loaded in the WebView, no" \
        "'not secure' block; screenshot $shot"
}

# Not in `all`: Google judges "may not be secure" once an identifier is sent.
# A made-up @example.com one touches no real account and types no password;
# the answer is risk-based (repeat probes get blocked): a signal, no verdict.
phase_login_probe() {
    local dump bounds shot="$SHOT_DIR/login_probe.png"
    bounds="$(open_login_page)"
    read -r x1 y1 x2 y2 <<<"$bounds"
    adb_ shell input -d 0 tap $(((x1 + x2) / 2)) $(((y1 + y2) / 2))
    adb_ shell input -d 0 text "tunedeck-e2e-probe@example.com"
    adb_ shell input -d 0 keyevent 66
    sleep 7
    dump="$(finish_login "$shot")"
    if grep -qi "may not be secure" <<<"$dump"; then
        fail "Google blocked the WebView after the identifier step ($shot)"
    fi
    grep -qiE "find (this|your Google) account" <<<"$dump" \
        || fail "identifier step did not answer as expected (see $shot)"
    echo "login_probe: identifier step answered, no 'not secure' block; $shot"
}

main() {
    local phase="${1:-all}"
    require_tools
    case "$phase" in
        launch | search | play | download | rss | login | login_probe | sponsor | autodl | offline \
            | artist | artist_ui | channel | ytsearch | browse | queue | title_fail | retag) "phase_$phase" ;;
        all) phase_launch && phase_search && phase_play && phase_download && phase_rss \
            && phase_login && phase_sponsor && phase_autodl && phase_offline && phase_browse && phase_queue ;;
        *)
            echo "Usage: $(basename "$0") [launch|search|play|download|rss|login|login_probe|sponsor|autodl|offline|artist|artist_ui|channel|ytsearch|browse|queue|title_fail|retag|all]" >&2
            exit 2
            ;;
    esac
    echo "PASS: $phase"
}

main "$@"
