#!/bin/bash

# ============================================================================
# check_latency.sh — drive plays on the emulator so latency_report.sh has
# samples of every source. Debug APK only (UI self-test channel + run-as).
#
#   cold <id>...        tap play on never-seen ids; wait until audible
#   prefetched <id>...  show the row (prefetch hint), wait until the core has
#                       extracted it plus SETTLE_S (3), then tap play
#   download <id>...    download the ids (wait for the files)
#   local <id>...       restart the app (re-index), tap play on downloaded ids
#   settings [off|on]   auto_download off (so measuring plays start no
#                       background yt-dlp download) and restart the app;
#                       restore with `settings on`
# Each play finishes when the player reports a moving playhead; read the
# numbers with scripts/latency_report.sh -s "$ANDROID_SERIAL".
#
# Usage: scripts/check_latency.sh <phase> [id...]
# Needs: adb, jq, gh. Exit: 0 ok | 1 failed | 2 usage/setup error.
# ============================================================================

set -euo pipefail

export POLL_S="${POLL_S:-50}"
# shellcheck source=scripts/lib_selftest.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib_selftest.sh"

ui() {
    local params="${2:-}"
    selftest "$1" "${params:-"{}"}" "ui_$1" false true
}

# wait_audible <id> <seconds>: poll until <id> (video id, or the title of a
# local file) plays with a
# moving playhead; the previous track keeps playing while the new one loads.
wait_audible() {
    local id="$1" limit="$2" waited=0 state="{}"
    while ((waited < limit)); do
        state="$(ui state)"
        if jq -e --arg id "$id" \
            '(.video_id == $id or .title == $id) and .playing and .processing == "ready" and .position_ms > 0' \
            >/dev/null <<<"$state"; then
            jq -r '"  playing from \(.source | split("/")[2])"' <<<"$state"
            return 0
        fi
        sleep 1
        waited=$((waited + 1))
    done
    fail "not playing after ${limit}s: $state"
}

foreground() {
    adb_ shell input -d 0 keyevent 224
    adb_ shell am start -W -n "$PKG/.MainActivity" >/dev/null
}

# extracted <id>: has the core logged a finished extraction of <id>?
extracted() {
    adb_ exec-out run-as "$PKG" cat files/latency.jsonl 2>/dev/null \
        | jq -e -s --arg id "$1" \
            'any(.[]; .side == "core" and .event == "extract" and .video_id == $id and .ok == true)' \
            >/dev/null
}

phase_cold() {
    local id
    foreground
    for id in "$@"; do
        echo "cold $id"
        ui play_youtube "{\"video_id\":\"$id\"}" >/dev/null
        wait_audible "$id" 45
    done
}

phase_prefetched() {
    local id waited
    foreground
    for id in "$@"; do
        echo "prefetched $id"
        ui shown "{\"video_id\":\"$id\"}" >/dev/null
        waited=0
        until extracted "$id"; do
            ((waited++ < 40)) || fail "no extraction of $id after 40s"
            sleep 1
        done
        # A user needs a moment between seeing a row and tapping it; the
        # background preparation of the stream gets that long (default 3 s).
        sleep "${SETTLE_S:-3}"
        ui play_youtube "{\"video_id\":\"$id\"}" >/dev/null
        wait_audible "$id" 15
    done
}

phase_download() {
    local id job state waited
    for id in "$@"; do
        echo "download $id"
        job="$(selftest download_start "{\"source\":\"youtube\",\"video_id\":\"$id\"}" lat_dl)"
        no_error "$job" download_start
        job="$(jq -r .result.job_id <<<"$job")"
        waited=0
        while :; do
            state="$(selftest download_status "{\"job_id\":\"$job\"}" lat_dl_status)"
            case "$(jq -r .result.state <<<"$state")" in
                done) break ;;
                failed) fail "download failed: $(jq -c .result <<<"$state")" ;;
            esac
            ((waited++ < 45)) || fail "download of $id not done"
            sleep 1
        done
    done
}

phase_local() {
    local id
    # The downloads index loads at start-up: restart so it sees the files.
    adb_ shell am force-stop "$PKG"
    foreground
    sleep 5
    for id in "$@"; do
        echo "local $id"
        ui play_youtube "{\"video_id\":\"$id\"}" >/dev/null
        wait_audible "$id" 15
    done
}

phase_settings() {
    local flag=false
    [[ "${1:-off}" == on ]] && flag=true
    no_error "$(selftest settings_set "{\"auto_download\":$flag}" lat_settings)" settings_set
    # The app reads settings once at start-up: restart so AutoDownloader sees it.
    adb_ shell am force-stop "$PKG"
    foreground
    sleep 3
    echo "auto_download=$flag (app restarted)"
}

main() {
    local phase="${1:-}"
    shift || true
    require_tools
    case "$phase" in
        cold | prefetched | download | local | settings) "phase_$phase" "$@" ;;
        *)
            echo "Usage: $(basename "$0") cold|prefetched|download|local|settings [id...]" >&2
            exit 2
            ;;
    esac
}

main "$@"
