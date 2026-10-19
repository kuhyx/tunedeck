# shellcheck shell=bash
# Artist / channel / YouTube-search phases of check_android_e2e.sh (sourced
# via lib_e2e_features.sh, after lib_selftest.sh and the ui helpers).
#
#   artist    a YouTube Music song with ONE artist id: `artist` has songs
#             and collabs shelves, `artist_section songs` lists > 5
#   artist_ui that song plays, the mini player opens now-playing, its artist
#             line opens the artist page (dump: "subscribers" + "Songs")
#   channel   a channel from search_youtube(channels): videos page 0 has a
#             next_page, page 1 adds new video ids; live / playlists answer
#   ytsearch  search_youtube channels -> channel hits, playlists ->
#             yt_playlist hits, and browse(yt_playlist) lists videos
#   browse    artist + artist_ui + channel + ytsearch (> 60 s, like `all`)

readonly ARTIST_QUERY="${ARTIST_QUERY:-Daft Punk Around the World}"
readonly CHANNEL_QUERY="${CHANNEL_QUERY:-Lofi Girl}"
readonly PLAYLIST_QUERY="${PLAYLIST_QUERY:-lofi hip hop}"

# core <method> <params-json> <name>: a core call that must not fail;
# prints its .result.
core() {
    local report
    report="$(selftest "$1" "$2" "$3")"
    no_error "$report" "$1"
    jq -c '.result' <<<"$report"
}

# tap_text <fixed-string>: tap the centre of the first dumped node whose
# attributes contain the string (fixed match: titles hold regex chars).
tap_text() {
    local line="" bounds tries=0
    while [[ -z "$line" ]] && ((tries++ < 10)); do
        line="$( (ui_dump | grep -F -- "$1" || true) | head -1)"
        [[ -n "$line" ]] || sleep 1
    done
    [[ -n "$line" ]] || fail "no on-screen node with '$1'"
    bounds="$(sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p' <<<"$line")"
    read -r x1 y1 x2 y2 <<<"$bounds"
    adb_ shell input -d 0 tap $(((x1 + x2) / 2)) $(((y1 + y2) / 2))
}

# artist_track: {video_id, title, artists, artist_ids} of an ARTIST_QUERY
# song crediting exactly ONE artist id (quotes stripped: the bridge
# single-quotes its params).
artist_track() {
    local hits track
    hits="$(core search_music "{\"query\":\"$ARTIST_QUERY\",\"filter\":\"songs\"}" e2e_artist_search)"
    track="$(jq -c '[.items[] | select([.artist_ids[] | select(. != null)] | length == 1)][0]
        // empty | {video_id, title: (.title | gsub("[\u0027\"]"; "")),
        artists: [.artists[] | gsub("[\u0027\"]"; "")], artist_ids}' <<<"$hits")"
    [[ -n "$track" ]] || fail "no '$ARTIST_QUERY' song with exactly one artist id"
    printf '%s\n' "$track"
}

phase_artist() {
    local track artist_id page songs
    track="$(artist_track)"
    artist_id="$(jq -r '[.artist_ids[] | select(. != null)][0]' <<<"$track")"
    page="$(core artist "{\"artist_id\":\"$artist_id\"}" e2e_artist_page)"
    jq -e '[.sections[].key] | index("songs") and index("collabs")' >/dev/null <<<"$page" \
        || fail "artist $artist_id: no songs/collabs shelf: $(jq -c '[.sections[].key]' <<<"$page")"
    songs="$(core artist_section "{\"artist_id\":\"$artist_id\",\"section\":\"songs\"}" e2e_artist_songs)"
    (($(jq '.items | length' <<<"$songs") > 5)) || fail "artist_section songs: $(jq '.items | length' <<<"$songs") items"
    echo "artist: $(jq -r .name <<<"$page") ($artist_id):" \
        "$(jq '.sections | length' <<<"$page") shelves, $(jq '.items | length' <<<"$songs") songs"
}

phase_artist_ui() {
    local track params dump
    track="$(artist_track)"
    foreground
    params="$(jq -nc --arg t "$track" '{video_id: ($t | fromjson).video_id, track_json: $t}')"
    ui play_youtube "$params" >/dev/null
    wait_playing 25 >/dev/null
    # Paused first: a moving seek bar keeps uiautomator from ever going idle.
    ui pause >/dev/null
    # Mini player -> now playing, by its fixed semantics label: the title it
    # shows is the resolved one and may differ from the search row's.
    tap_text 'Open now playing'
    sleep 2
    tap_text 'Go to artist'
    sleep 3
    dump="$(ui_dump)"
    ui close_route >/dev/null
    ui close_route >/dev/null
    grep -q 'subscribers' <<<"$dump" || fail "artist page did not open from now-playing"
    grep -q 'Songs' <<<"$dump" || fail "artist page has no Songs shelf on screen"
    echo "artist_ui: the now-playing artist line of" \
        "'$(jq -r .title <<<"$track")' opened its artist page"
}

phase_channel() {
    local hits id p0 p1 fresh
    hits="$(core search_youtube "{\"query\":\"$CHANNEL_QUERY\",\"filter\":\"channels\"}" e2e_channel_search)"
    id="$(jq -r '.collections[0].browse_id // empty' <<<"$hits")"
    [[ -n "$id" ]] || fail "no channel for '$CHANNEL_QUERY'"
    p0="$(core channel "{\"channel_id\":\"$id\",\"tab\":\"videos\",\"page\":0}" e2e_channel_p0)"
    jq -e '(.items | length) > 0 and .next_page != null' >/dev/null <<<"$p0" \
        || fail "channel $id page 0: $(jq -c '{n: (.items | length), next_page}' <<<"$p0")"
    p1="$(core channel "{\"channel_id\":\"$id\",\"tab\":\"videos\",\"page\":$(jq .next_page <<<"$p0")}" e2e_channel_p1)"
    fresh="$(jq -n --argjson a "$p0" --argjson b "$p1" \
        '[$b.items[].video_id] - [$a.items[].video_id] | length')"
    ((fresh > 0)) || fail "channel $id page 1 added no new videos"
    core channel "{\"channel_id\":\"$id\",\"tab\":\"live\"}" e2e_channel_live >/dev/null
    core channel "{\"channel_id\":\"$id\",\"tab\":\"playlists\"}" e2e_channel_lists >/dev/null
    echo "channel: $(jq -r .title <<<"$p0") ($id): page 0 $(jq '.items | length' <<<"$p0")" \
        "videos, page 1 +$fresh new; live and playlists tabs answer"
}

phase_ytsearch() {
    local chans lists pl items
    chans="$(core search_youtube "{\"query\":\"$CHANNEL_QUERY\",\"filter\":\"channels\"}" e2e_yt_channels)"
    jq -e '(.collections | length) > 0 and all(.collections[]; .kind == "channel")' \
        >/dev/null <<<"$chans" || fail "channel search: $(jq -c '[.collections[].kind]' <<<"$chans")"
    lists="$(core search_youtube "{\"query\":\"$PLAYLIST_QUERY\",\"filter\":\"playlists\"}" e2e_yt_playlists)"
    pl="$(jq -r '[.collections[] | select(.kind == "yt_playlist")][0].browse_id // empty' <<<"$lists")"
    [[ -n "$pl" ]] || fail "no yt_playlist hit for '$PLAYLIST_QUERY'"
    items="$(core browse "{\"browse_id\":\"$pl\",\"kind\":\"yt_playlist\"}" e2e_yt_browse | jq '.items | length')"
    ((items > 0)) || fail "yt_playlist $pl has no videos"
    echo "ytsearch: $(jq '.collections | length' <<<"$chans") channels," \
        "playlist $pl with $items videos"
}

phase_browse() { phase_artist && phase_artist_ui && phase_channel && phase_ytsearch; }
