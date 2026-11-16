# shellcheck shell=bash
# Original-title phases of check_android_e2e.sh (rule 8) for an
# embedding-disabled video, where oEmbed answers 401 (sourced there, after
# lib_selftest.sh and its ui/wait_playing/foreground helpers).
#
#   title_fail  every title lookup fails (debug fault `fault_title_lookup`,
#               injected, not a real outage: the lookups share YouTube's hosts
#               with extraction): TITLE_VIDEO still plays, shows the extractor
#               title, and latency.jsonl gains `title_original ok:false`
#   retag       an old download of TITLE_VIDEO whose stored title is YouTube's
#               English translation (SEEDED_TITLE, written into downloads.json
#               with run-as: the emulator's YouTube answers untranslated, so no
#               real translated download can be made there): audit_downloads
#               counts it retagged and downloads_list shows the uploader's title

# k5wQwvHdNBo: Xili "Mesmerizer", embedding disabled (oEmbed 401, 2026-11).
readonly TITLE_VIDEO="${TITLE_VIDEO:-k5wQwvHdNBo}"
readonly TITLE_QUERY="${TITLE_QUERY:-Xili Mesmerizer}"
readonly ROW_TITLE="e2e placeholder row title"
# Uploader's title (player_nohl, 2026-11-16): "Mesmerizer/メズマライザー • Cover
# Español 【 𝑿𝒊𝒍𝒊✧】". The stand-in translation changes the part a translation
# would; the check wants that part back.
readonly SEEDED_TITLE="${SEEDED_TITLE:-Mesmerizer/Mesmerizer • Spanish Cover 【 𝑿𝒊𝒍𝒊✧】}"
readonly ORIGINAL_MARK="${ORIGINAL_MARK:-メズマライザー • Cover Español}"
readonly INDEX="files/state/downloads.json"

fault() {
    local report
    report="$(selftest fault_title_lookup "{\"on\":$1,\"tag\":\"${2:-}\"}" e2e_fault)"
    no_error "$report" fault_title_lookup
}

# title_path: TITLE_VIDEO's download path in downloads_list, or nothing.
title_path() {
    local report
    report="$(selftest downloads_list '{}' e2e_title_list)"
    no_error "$report" downloads_list
    jq -r --arg id "$TITLE_VIDEO" '.result.items[] | select(.video_id == $id) | .path' \
        <<<"$report" | head -1
}

# video_row: play_youtube params for TITLE_VIDEO as a search row (its real
# channel id: only video rows take StreamInfo's title) with a placeholder
# title, so the title the player shows can only have come from StreamInfo.
video_row() {
    local report row
    report="$(selftest search_youtube "{\"query\":\"$TITLE_QUERY\"}" e2e_title_search)"
    no_error "$report" search_youtube
    row="$(jq -c --arg id "$TITLE_VIDEO" --arg t "$ROW_TITLE" \
        'first(.result.items[] | select(.video_id == $id)) | .title = $t' <<<"$report")"
    [[ -n "$row" ]] || fail "search '$TITLE_QUERY' did not find $TITLE_VIDEO"
    jq -nc --arg r "$row" '{video_id: ($r | fromjson).video_id, track_json: $r}'
}

# latency_events <nonce>: title_original records whose error carries <nonce>.
latency_events() {
    adb_ shell run-as "$PKG" cat files/latency.jsonl 2>/dev/null \
        | jq -c --arg id "$TITLE_VIDEO" --arg n "$1" \
            'select(.event == "title_original" and .video_id == $id
                and .ok == false and ((.error // "") | contains($n)))' 2>/dev/null || true
}

phase_title_fail() {
    local path nonce state title events
    path="$(title_path)"
    if [[ -n "$path" ]]; then # a local copy would play without any lookup
        no_error "$(selftest delete_local "{\"paths\":[\"$path\"]}" e2e_title_del)" delete_local
    fi
    adb_ shell am force-stop "$PKG" # a fresh UI: none of its state knows a deleted copy
    phase_launch >/dev/null
    nonce="e2e-$(date +%s)"
    trap 'fault false >/dev/null 2>&1 || true' EXIT
    fault true "$nonce"
    foreground
    ui play_youtube "$(video_row)" >/dev/null
    state="$(wait_playing 30)"
    title="$(jq -r '.title // ""' <<<"$state")"
    [[ -n "$title" && "$title" != "$ROW_TITLE" ]] || fail "not retitled from StreamInfo: $state"
    jq -e '.source | startswith("http")' >/dev/null <<<"$state" \
        || fail "played a local copy, not an extraction: $state"
    for _ in 1 2 3 4 5; do
        events="$(latency_events "$nonce")"
        [[ -n "$events" ]] && break
        sleep 1
    done
    [[ -n "$events" ]] || fail "no title_original ok:false for $TITLE_VIDEO in latency.jsonl"
    ui pause >/dev/null
    fault false
    trap - EXIT
    echo "title_fail: lookups failed (injected), $TITLE_VIDEO played with extractor" \
        "title '$title'; latency: $(head -1 <<<"$events")"
}

download_title() {
    local job state waited=0
    job="$(selftest download_start "{\"source\":\"youtube\",\"video_id\":\"$TITLE_VIDEO\"}" e2e_title_dl)"
    no_error "$job" download_start
    job="$(jq -r .result.job_id <<<"$job")"
    while :; do
        state="$(selftest download_status "{\"job_id\":\"$job\"}" e2e_title_dl_status)"
        case "$(jq -r .result.state <<<"$state")" in
            done) return 0 ;;
            failed) fail "download failed: $(jq -c .result <<<"$state")" ;;
        esac
        ((waited++ < 60)) || fail "download not done: $(jq -c .result <<<"$state")"
        sleep 1
    done
}

# seed_title <title>: rewrite TITLE_VIDEO's downloads.json title (app stopped).
seed_title() {
    local index
    adb_ shell am force-stop "$PKG"
    index="$(adb_ shell run-as "$PKG" cat "$INDEX")"
    jq -c --arg id "$TITLE_VIDEO" --arg t "$1" \
        'map(if .video_id == $id then .title = $t else . end)' <<<"$index" \
        | adb_ shell run-as "$PKG" sh -c "'cat > $INDEX'"
    adb_ shell run-as "$PKG" cat "$INDEX" | jq -e --arg id "$TITLE_VIDEO" --arg t "$1" \
        'any(.[]; .video_id == $id and .title == $t)' >/dev/null || fail "seeding $INDEX failed"
}

phase_retag() {
    local audit shown
    [[ -n "$(title_path)" ]] || download_title
    seed_title "$SEEDED_TITLE"
    audit="$(selftest audit_downloads '{}' e2e_title_audit)"
    no_error "$audit" audit_downloads
    jq -e '.result.retagged >= 1' >/dev/null <<<"$audit" \
        || fail "audit retagged nothing: $(jq -c .result <<<"$audit")"
    shown="$(selftest downloads_list '{}' e2e_title_list | jq -r --arg id "$TITLE_VIDEO" \
        '.result.items[] | select(.video_id == $id) | .title')"
    [[ "$shown" == *"$ORIGINAL_MARK"* ]] || fail "Downloads shows '$shown', not the uploader's title"
    echo "retag: seeded '$SEEDED_TITLE' -> audit $(jq -c .result <<<"$audit") -> Downloads shows '$shown'"
}
