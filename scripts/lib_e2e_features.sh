# shellcheck shell=bash
# SponsorBlock + auto-download phases of check_android_e2e.sh (sourced there,
# after lib_selftest.sh and its ui/wait_playing/foreground helpers).
#
#   sponsor  a video with a SponsorBlock "sponsor" skip segment plays; the
#            playhead is put 3 s before the segment and must land past its end
#   autodl   a not-yet-downloaded track is played (no Download tap) and shows
#            up in downloads_list and MediaStore Music/tunedeck/
#   offline  airplane mode on: extract_audio fails, yet that track plays from
#            its local file (file:// source); airplane mode restored on exit

# 7nizz01KVQM: sponsor 54.8-142.1 s, 5 votes (2026-10-16, via the
# hashed-prefix API). The phase re-reads the segment, so only its existence
# is assumed; override with SPONSOR_VIDEO when it disappears.
readonly SPONSOR_VIDEO="${SPONSOR_VIDEO:-7nizz01KVQM}"
# Short videos, first one not downloaded yet wins (MediaStore keeps a path's
# first export, so a rerun needs a fresh one). Override with AUTODL_VIDEOS.
read -r -a AUTODL_CANDIDATES <<<"${AUTODL_VIDEOS:-J---aiyznGQ _OBlgSz8sSM 9bZkp7q19f0 kffacxfA7G4}"
readonly AUTODL_STATE="$SHOT_DIR/autodl_video"

# downloaded_ids: video ids in downloads_list, one per line.
downloaded_ids() {
    local report
    report="$(selftest downloads_list '{}' e2e_dl_list)"
    no_error "$report" downloads_list
    jq -r '.result.items[].video_id // empty' <<<"$report"
}

# poll <seconds> <jq-filter>: UI state until the filter holds; prints it.
poll_state() {
    local limit="$1" filter="$2" waited=0 state
    while ((waited < limit)); do
        state="$(ui state)"
        if jq -e "$filter" >/dev/null <<<"$state"; then
            printf '%s\n' "$state"
            return 0
        fi
        sleep 1
        waited=$((waited + 1))
    done
    fail "UI state never matched '$filter' in ${limit}s: $state"
}

phase_sponsor() {
    local report seg start_ms end_ms state
    report="$(selftest sponsor_segments "{\"video_id\":\"$SPONSOR_VIDEO\"}" e2e_sponsor)"
    no_error "$report" sponsor_segments
    seg="$(jq -c '[.result.segments[] | select(.category == "sponsor" and .action_type == "skip")][0] // empty' <<<"$report")"
    [[ -n "$seg" ]] || fail "no sponsor skip segment for $SPONSOR_VIDEO any more: set SPONSOR_VIDEO"
    start_ms="$(jq '.start_s * 1000 | floor' <<<"$seg")"
    end_ms="$(jq '.end_s * 1000 | floor' <<<"$seg")"
    foreground
    ui play_youtube "{\"video_id\":\"$SPONSOR_VIDEO\"}" >/dev/null
    wait_playing 25 >/dev/null
    poll_state 10 '.segments | length > 0' >/dev/null
    ui seek "{\"position_ms\":$((start_ms - 3000))}" >/dev/null
    state="$(poll_state 15 ".position_ms >= $((end_ms - 500)) and .skips >= 1")"
    ui pause >/dev/null
    echo "sponsor: $SPONSOR_VIDEO segment ${start_ms}-${end_ms} ms skipped:" \
        "playhead $(jq .position_ms <<<"$state") ms, skips $(jq .skips <<<"$state")"
}

phase_autodl() {
    local have id="" waited=0 rows=""
    have="$(downloaded_ids)"
    for candidate in "${AUTODL_CANDIDATES[@]}"; do
        grep -qx -- "$candidate" <<<"$have" || { id="$candidate"; break; }
    done
    [[ -n "$id" ]] || fail "every AUTODL_VIDEOS candidate is downloaded already"
    foreground
    ui play_youtube "{\"video_id\":\"$id\"}" >/dev/null
    wait_playing 25 >/dev/null
    until downloaded_ids | grep -qx -- "$id"; do
        ((waited++ < 25)) || fail "$id not in downloads_list ${waited}s after it played"
        sleep 1
    done
    for _ in 1 2 3 4 5; do
        rows="$(adb_ shell content query --uri content://media/external/audio/media \
            --projection _display_name:relative_path \
            --where "\"relative_path='Music/tunedeck/'\"" 2>/dev/null | grep -- "$id" || true)"
        [[ -n "$rows" ]] && break
        sleep 1
    done
    [[ -n "$rows" ]] || fail "no MediaStore row for $id under Music/tunedeck/"
    ui pause >/dev/null
    mkdir -p "$SHOT_DIR"
    printf '%s\n' "$id" >"$AUTODL_STATE"
    echo "autodl: played $id, no Download tap -> downloads_list + MediaStore: $rows"
}

airplane() { adb_ shell cmd connectivity airplane-mode "$1" >/dev/null; }

phase_offline() {
    local id report state
    id="${AUTODL_VIDEO:-$(cat "$AUTODL_STATE" 2>/dev/null || true)}"
    [[ -n "$id" ]] || fail "no downloaded track: run the autodl phase first"
    downloaded_ids | grep -qx -- "$id" || fail "$id is not downloaded"
    # The emulator is shared: always give the network back.
    trap 'airplane disable' EXIT
    airplane enable
    sleep 3
    report="$(selftest extract_audio "{\"video_id\":\"$id\"}" e2e_offline_extract)"
    jq -e '.result.error' >/dev/null <<<"$report" \
        || fail "still online: extract_audio answered $(jq -c .result <<<"$report")"
    foreground
    ui play_youtube "{\"video_id\":\"$id\"}" >/dev/null
    state="$(wait_playing 20)"
    jq -e '.source | startswith("file://")' >/dev/null <<<"$state" \
        || fail "offline play did not use the local file: $state"
    ui pause >/dev/null
    airplane disable
    trap - EXIT
    echo "offline: extract_audio failed ($(jq -r .result.error.code <<<"$report"))," \
        "$id played from $(jq -r .source <<<"$state")"
}

# shellcheck source=scripts/lib_e2e_browse.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib_e2e_browse.sh"
# shellcheck source=scripts/lib_e2e_queue.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib_e2e_queue.sh"
# shellcheck source=scripts/lib_e2e_title.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib_e2e_title.sh"
