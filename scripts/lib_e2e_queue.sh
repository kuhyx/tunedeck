# shellcheck shell=bash
# Queue phase of check_android_e2e.sh (sourced via lib_e2e_features.sh, after
# the ui / wait_playing / poll_state helpers). Positions are in play order.
#
#   queue  "Start radio" from RADIO_SEED: >= 10 items, the seed first and
#          playing; "Play next" VIDEO_ID lands right after the current item;
#          move 3->6 and remove 2 change the order exactly so; pause saves the
#          queue in the core (queue_get), and after force-stop + relaunch the
#          same queue and position come back

# A song with a long YouTube Music radio (override with RADIO_SEED).
readonly RADIO_SEED="${RADIO_SEED:-kJQP7kiw5Fk}"

# expect_queue <state-json> <ids-json> <what>: the queue starts with exactly
# <ids> (a running radio may append more at the end meanwhile).
expect_queue() {
    jq -e --argjson want "$2" '.queue[:($want | length)] == $want' >/dev/null <<<"$1" \
        || fail "$3: queue is $(jq -c .queue <<<"$1"), wanted $2"
}

phase_queue() {
    local state n want report saved
    foreground
    state="$(ui start_radio "{\"video_id\":\"$RADIO_SEED\"}")"
    jq -e '.error' >/dev/null <<<"$state" && fail "start_radio: $state"
    state="$(wait_playing 25)"
    n="$(jq '.queue | length' <<<"$state")"
    ((n >= 10)) || fail "radio queue has $n items, wanted >= 10"
    jq -e --arg id "$RADIO_SEED" '.queue[0] == $id and .queue_pos == 0 and .radio' \
        >/dev/null <<<"$state" || fail "radio: seed not first and current: $state"

    state="$(ui play_next "{\"video_id\":\"$VIDEO_ID\"}")"
    jq -e --arg id "$VIDEO_ID" '.queue[.queue_pos + 1] == $id' >/dev/null <<<"$state" \
        || fail "play next: $VIDEO_ID not at current+1: $(jq -c '[.queue_pos, .queue]' <<<"$state")"

    want="$(jq -c '.queue | .[3] as $x | del(.[3]) | .[:6] + [$x] + .[6:]' <<<"$state")"
    state="$(ui move '{"from":3,"to":6}')"
    expect_queue "$state" "$want" "move 3->6"
    want="$(jq -c 'del(.[2])' <<<"$want")"
    state="$(ui remove '{"position":2}')"
    expect_queue "$state" "$want" "remove 2"

    # Pause saves at once: the core must hold exactly what the UI shows.
    ui pause >/dev/null
    sleep 1
    state="$(ui state)"
    report="$(selftest queue_get '{}' e2e_queue_get)"
    no_error "$report" queue_get
    jq -e '.result.snapshot' >/dev/null <<<"$report" || fail "core has no saved queue after pause"
    saved="$(jq -c '.result.snapshot | {queue: [.items[].track.video_id], pos: .index, radio: .radio_tag}' <<<"$report")"
    jq -e --argjson s "$saved" '.queue == $s.queue and .queue_pos == $s.pos' >/dev/null <<<"$state" \
        || fail "core saved $saved, UI shows $(jq -c '[.queue_pos, .queue]' <<<"$state")"

    adb_ shell am force-stop "$PKG"
    foreground
    state="$(poll_state 30 "(.queue == $(jq -c .queue <<<"$saved")) and .queue_pos == $(jq .pos <<<"$saved")")"
    jq -e '.radio' >/dev/null <<<"$state" || fail "relaunch: radio not resumed: $state"
    echo "queue: radio from $RADIO_SEED -> $n items (seed first, playing); play next" \
        "$VIDEO_ID at current+1; move 3->6 and remove 2 as expected; relaunch restored" \
        "$(jq '.queue | length' <<<"$state") items at position $(jq .queue_pos <<<"$state")," \
        "radio $(jq -r .radio <<<"$saved")"
}
