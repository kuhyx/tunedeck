# tunedeck core API: search details

Part of the core API contract ([DOCS-api.md](DOCS-api.md)).

## Search metadata

- **VideoDetails** `{video_id, upload_date?: "YYYY-MM-DD", timestamp?: int, view_count?: int, like_count?: int, comment_count?: int}`
  (from a full yt-dlp extraction of the watch page; `timestamp` = exact epoch seconds; any
  field YouTube did not give is null, never guessed)

| method | params | result |
|---|---|---|
| `video_details` | `{video_id}` | `VideoDetails` (one full yt-dlp extraction, seconds; answers cached 6 h per id, failures not cached. The app asks for the visible search rows a few at a time) |

`search_youtube` goes through yt-dlp's `/results?search_query=…&sp=…` URL for
every filter, `page` n = rows `20n+1 … 20n+20` (`playlist_items`; yt-dlp walks
the earlier result pages again, so rows may shift between pages and the app
dedupes by `video_id`). `next_page` is set when the page came back full. For
`videos`, `sp` is YouTube's own search protobuf (`tunedeck_core/search_sp.py`):
field 1 = sort (`upload_date` 2, `view_count` 3, `relevance` omitted), field 2
= filters {1: uploaded (`hour` 1 … `year` 5), 2: type video, 3: duration
(`short` < 4 min = 1, `long` > 20 min = 2, `medium` = 3)}, field 30 = 1; with
no sort and no filter it equals yt-dlp's `ytsearch` params (`EgIQAfABAQ==`).
`sort`/`uploaded`/`duration` with `channels`/`playlists` are `bad_params`.
Flat listings (search, channel tabs, playlists) run with yt-dlp's
`youtubetab:approximate_date` extractor arg, which fills Track `published`.
