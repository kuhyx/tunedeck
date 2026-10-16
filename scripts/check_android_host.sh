#!/bin/bash

# ============================================================================
# check_android_host.sh — prove the Chaquopy host works on the emulator.
#
# Drives the debug-only SelfTestReceiver over adb (the emulator has YouTube
# network access; this PC's /etc/hosts does not) and checks:
#   update   ytdlp_update succeeds and loads a yt-dlp build
#   version  ytdlp_version == latest tag of yt-dlp/yt-dlp-master-builds
#   extract  extract_audio returns a googlevideo URL whose first bytes the
#            app fetches with the returned headers (HTTP 200/206), and yt-dlp
#            logged no "JS runtime missing / formats may be missing" warning
#
# The emulator has no curl or TLS client in `adb shell`, so the byte fetch
# runs in-app (debug receiver, HttpURLConnection) with the returned headers.
#
# Usage: scripts/check_android_host.sh [update|version|extract|all]
#   Phases exist so each one fits a 60 s action cap; `all` runs them in order.
# Needs: adb, jq, gh. Exit: 0 pass | 1 check failed | 2 usage/setup error.
# ============================================================================

set -euo pipefail

readonly SERIAL="${ANDROID_SERIAL:-emulator-5584}"
readonly PKG="com.kuhy.tunedeck"
readonly RECEIVER="$PKG/.SelfTestReceiver"
readonly VIDEO_ID="jNQXAC9IVRw"
readonly POLL_S="${POLL_S:-50}"
# yt-dlp's wording when no usable JS runtime solved the YouTube challenges.
readonly BAD_WARNING='javascript runtime|js runtime|formats may be missing|challenge solving failed|signature solving failed|n challenge'

adb_() { adb -s "$SERIAL" "$@"; }

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

require_tools() {
    local tool
    for tool in adb jq gh; do
        command -v "$tool" >/dev/null 2>&1 || {
            echo "error: $tool not installed" >&2
            exit 2
        }
    done
    adb_ get-state >/dev/null 2>&1 || {
        echo "error: $SERIAL not attached" >&2
        exit 2
    }
    adb_ shell pm path "$PKG" >/dev/null 2>&1 || fail "$PKG not installed on $SERIAL"
}

# selftest <method> <params-json> <name> [probe]: run one API call in-app and
# print the receiver's JSON report {result, warnings, probe?}.
selftest() {
    local method="$1" params="$2" name="$3" probe="${4:-false}"
    local file="files/selftest/$name.json" waited=0 out
    adb_ shell run-as "$PKG" rm -f "$file" >/dev/null 2>&1 || true
    adb_ shell am broadcast --include-stopped-packages -n "$RECEIVER" \
        --es method "$method" --es params "'$params'" --es out "$name" \
        --ez probe "$probe" >/dev/null
    while ((waited < POLL_S)); do
        if out="$(adb_ shell run-as "$PKG" cat "$file" 2>/dev/null)" \
            && jq -e . >/dev/null 2>&1 <<<"$out"; then
            printf '%s\n' "$out"
            return 0
        fi
        sleep 1
        waited=$((waited + 1))
    done
    fail "$method: no report after ${POLL_S}s"
}

no_error() {
    local report="$1" what="$2"
    if jq -e '.result.error' >/dev/null <<<"$report"; then
        fail "$what returned $(jq -c '.result.error' <<<"$report")"
    fi
}

phase_update() {
    local report
    report="$(selftest ytdlp_update '{}' update)"
    no_error "$report" ytdlp_update
    echo "update: $(jq -c '.result' <<<"$report")"
}

phase_version() {
    local report got want
    want="$(gh api repos/yt-dlp/yt-dlp-master-builds/releases/latest --jq .tag_name)"
    report="$(selftest ytdlp_version '{}' version)"
    no_error "$report" ytdlp_version
    got="$(jq -r '.result.version // "none"' <<<"$report")"
    [[ "$got" == "$want" ]] || fail "yt-dlp on device is $got, latest master is $want"
    echo "version: $got == latest master $want"
}

phase_extract() {
    local report url host status bytes bad
    report="$(selftest extract_audio "{\"video_id\":\"$VIDEO_ID\"}" extract true)"
    no_error "$report" extract_audio
    url="$(jq -r '.result.url // ""' <<<"$report")"
    host="${url#https://}"
    host="${host%%/*}"
    [[ "$host" == *.googlevideo.com ]] || fail "stream host is '$host', not googlevideo"
    status="$(jq -r '.probe.status // 0' <<<"$report")"
    bytes="$(jq -r '.probe.bytes // 0' <<<"$report")"
    [[ "$status" == 200 || "$status" == 206 ]] \
        || fail "fetching the stream gave HTTP $status ($(jq -c '.probe' <<<"$report"))"
    ((bytes > 0)) || fail "stream fetch returned no bytes"
    bad="$(jq -r '.warnings[]' <<<"$report" | grep -i -E "$BAD_WARNING" || true)"
    [[ -z "$bad" ]] || fail "yt-dlp warned: $bad"
    echo "extract: '$(jq -r '.result.title' <<<"$report")'" \
        "$(jq -r '.result.duration_s' <<<"$report")s $(jq -r '.result.mime' <<<"$report")" \
        "host=$host probe=HTTP $status ${bytes}B" \
        "warnings=$(jq -c '.warnings' <<<"$report")"
}

main() {
    local phase="${1:-all}"
    require_tools
    case "$phase" in
        update) phase_update ;;
        version) phase_version ;;
        extract) phase_extract ;;
        all) phase_update && phase_version && phase_extract ;;
        *)
            echo "Usage: $(basename "$0") [update|version|extract|all]" >&2
            exit 2
            ;;
    esac
    echo "PASS: $phase"
}

main "$@"
