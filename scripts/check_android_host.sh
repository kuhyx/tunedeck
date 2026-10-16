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
#   core     the shared core answers: capabilities says youtube_available
#            with a yt-dlp version, and search_youtube finds VIDEO_ID
#
# The emulator has no curl or TLS client in `adb shell`, so the byte fetch
# runs in-app (debug receiver, HttpURLConnection) with the returned headers.
#
# Usage: scripts/check_android_host.sh [update|version|extract|core|all]
#   Phases exist so each one fits a 60 s action cap; `all` runs them in order.
# Needs: adb, jq, gh. Exit: 0 pass | 1 check failed | 2 usage/setup error.
# ============================================================================

set -euo pipefail

readonly VIDEO_ID="jNQXAC9IVRw"
# yt-dlp's wording when no usable JS runtime solved the YouTube challenges.
readonly BAD_WARNING='javascript runtime|js runtime|formats may be missing|challenge solving failed|signature solving failed|n challenge'

# shellcheck source=scripts/lib_selftest.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib_selftest.sh"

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

phase_core() {
    local report
    report="$(selftest capabilities '{}' caps)"
    no_error "$report" capabilities
    jq -e '.result.youtube_available == true and (.result.ytdlp_version | type == "string")' \
        >/dev/null <<<"$report" || fail "capabilities: $(jq -c '.result' <<<"$report")"
    report="$(selftest search_youtube '{"query":"me at the zoo"}' search)"
    no_error "$report" search_youtube
    jq -e --arg id "$VIDEO_ID" '[.result.items[].video_id] | index($id)' >/dev/null \
        <<<"$report" || fail "search_youtube did not find $VIDEO_ID"
    echo "core: $(jq -c '.result.items | length' <<<"$report") results," \
        "caps=$(jq -c '.result' <<<"$(selftest capabilities '{}' caps)")"
}

main() {
    local phase="${1:-all}"
    require_tools
    case "$phase" in
        update) phase_update ;;
        version) phase_version ;;
        extract) phase_extract ;;
        core) phase_core ;;
        all) phase_update && phase_version && phase_extract && phase_core ;;
        *)
            echo "Usage: $(basename "$0") [update|version|extract|core|all]" >&2
            exit 2
            ;;
    esac
    echo "PASS: $phase"
}

main "$@"
