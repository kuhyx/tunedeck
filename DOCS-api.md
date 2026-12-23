# tunedeck core API contract

The single surface between Flutter and the Python core
(`tunedeck_core.api.call(method, params) -> dict`). Android carries it over
the `tunedeck/core` MethodChannel (`call(method, paramsJson) -> json`),
desktop over `POST /api/call {method, params}`. The Dart mirror is
`packages/tunedeck_backend`. Change both sides together.

Every result is a JSON object. Failures are
`{"error": {"code": <code>, "message": str}}` with code one of
`youtube_unavailable`, `not_logged_in`, `network`, `extract_failed`,
`bad_params`, `not_found`, `internal`. A yt-dlp failure the network caused
(DNS, refused / reset, timeout, EACCES on connect) is `network`, like any
other transport failure; an HTTP answer (403, 404) keeps its usual code.
The Dart backend retries a truncated read (`ended prematurely`) of a
read-only method once.

## Shapes

- **Track** `{video_id, title, artists: [str], artist_ids: [str?], album?, duration_s?, thumbnail?, liked?, set_video_id?, channel_id?, live?: bool, view_count?: int, published?: int}`
  (`artist_ids` is parallel to `artists`, `null` where YouTube Music gave no id; open with `artist`.
  `channel_id` = the uploading YouTube channel, set on every all-of-YouTube row; open with `channel`.
  `live` = a stream that is live right now.
  `view_count` = total views (all-of-YouTube flat rows; YouTube Music rows parse its rounded
  `views` text, "81K" → 81000; null on a live row, whose count is viewers now).
  `published` = epoch seconds parsed from YouTube's relative "3 years ago" text on
  all-of-YouTube flat rows: approximate, show it only as an age; never on YouTube Music rows.
  Old hosts omit both keys; read absent as null)
- **Playlist** `{id, title, count?, thumbnail?}`
- **Collection** `{browse_id, kind: "album"|"artist"|"playlist"|"podcast"|"channel"|"yt_playlist", title, subtitle?, thumbnail?}` (non-song hits; `artist` opens with `artist`, `channel` with `channel`, everything else with `browse`)
- **ArtistSection** `{key: "songs"|"albums"|"singles"|"videos"|"playlists"|"related"|"collabs", title, items: [Track], collections: [Collection], more: bool}` (`more` = `artist_section` returns a longer list than this preview)
- **ArtistPage** `{id, name, thumbnail?, subscribers?, sections: [ArtistSection]}`
- **`Section`** `{title, items: [Track], collections: [Collection]}`
- **StreamInfo** `{url, headers: {str: str}, title, duration_s?, thumbnail?, mime?, live?: bool, source?: "innertube"|"ytdlp", ai_dub: bool}` (`live` = HLS manifest of a running stream; `source` = which extractor answered, for latency logs; `title` = the creator's untranslated title from YouTube oEmbed (when embedding is disabled: a `/player` request without `hl`, then yt-dlp asked in the video's own language, then Data API v3 if a key is configured), or the extractor's (possibly auto-translated) title when oEmbed failed or took over 1.5 s after extraction; `ai_dub` = the only audio YouTube offered was an AI voice-over (`acont=dubbed-auto`), played anyway)
- **Feed** `{url, title, author?, artwork?}`
- **Episode** `{guid, feed_url, title, published?, duration_s?, audio_url, mime?}` (`published` ISO-8601)
- **LocalTrack** `{path, title, artist?, album?, duration_s?, source: "youtube"|"rss"|"local", video_id?, guid?, itag?, audio_track_id?, acont?, filesize?, ai_dub?: bool, added_at?: int, size_bytes?: int}` (`title`/`artist` of a YouTube download = yt-dlp's music metadata `track`/`artist` when present, else the oEmbed original title / channel name, else yt-dlp's video title / uploader; `local` = any audio file found in the downloads dir that the core did not download itself; `video_id` set for YouTube downloads, `guid` = the episode guid for RSS ones, so the app can find the local copy of what it plays. The last five record which audio track a YouTube download saved: `itag`, `audio_track_id` (InnerTube `audioTrack.id`; null on the yt-dlp download path, which keeps only the language), `acont` (`original`, `dubbed`, `dubbed-auto`, `descriptive`, `secondary`, or null = untagged single-track video), `filesize` = YouTube's byte size of that track (before tagging), `ai_dub`; all null on RSS/local files and on downloads from before these fields existed. `added_at` = Unix seconds the download finished (`local` files and entries from before the field existed: the file mtime, stored once so an audit swap does not move it); `size_bytes` = the file's size on disk now (read on every list, never stored))
- Each `LocalTrack` also holds `shrunk_from?: int` and `shrink_error?: str` (see `downloads_shrink`).
- **Segment** `{category, action_type: "skip"|"mute"|"full"|"poi"|"chapter", start_s, end_s, uuid, description?}` (SponsorBlock; `start_s`/`end_s` are float seconds; `category` one of `sponsor`, `selfpromo`, `interaction`, `intro`, `outro`, `preview`, `filler`, `music_offtopic`, `exclusive_access`, `poi_highlight`, `chapter`; `description` = chapter name)
- **Settings** `{auto_download: bool, sponsorblock: bool, sponsor_categories: {<category>: bool}}` (all 11 categories always present; everything defaults to `true`)
- `Settings` also holds `encoder_url: str` and `encoder_token: str` (see `downloads_shrink`).
- **DownloadJob** `{job_id, state: "queued"|"running"|"done"|"failed", progress: 0..1, path?, error?}`

`?` = may be `null`. `duration_s` is an integer number of seconds.

## Methods

| method | params | result |
|---|---|---|
| `capabilities` | — | `{youtube_available: bool, ytdlp_version?}` |
| `ytdlp_version` | — | `{version?}` |
| `ytdlp_update` | — | `{version, updated: bool}` |
| `auth_status` | — | `{logged_in: bool, account_name?}` |
| `auth_set_cookies` | `{cookies: str}` (Cookie header form) | `{logged_in: bool, account_name?}` |
| `auth_logout` | — | `{}` |
| `search_music` | `{query, filter: "songs"\|"albums"\|"artists"\|"playlists"\|"podcasts"}` | `{items: [Track], collections: [Collection]}` (songs → items; other filters → collections) |
| `browse` | `{browse_id, kind}` | `{title, items: [Track]}` (album tracks, artist top songs, playlist tracks, podcast episodes, `yt_playlist` = every video of a YouTube playlist) |
| `artist` | `{artist_id}` | `ArtistPage` (shelf previews; `collabs` is always present, empty, `more: true`) |
| `artist_section` | `{artist_id, section}` (an ArtistSection key) | `{items: [Track], collections: [Collection]}` (the whole list) |
| `channel` | `{channel_id, tab: "videos"\|"live"\|"playlists", page?: int}` (page 0-based, 50 per page) | `{title, items: [Track], collections: [Collection], next_page?: int}` (videos/live → items newest first, live-now first; playlists → `yt_playlist` collections) |
| `search_youtube` | `{query, filter?: "videos"\|"channels"\|"playlists", page?: int, sort?: "relevance"\|"upload_date"\|"view_count", uploaded?: "hour"\|"today"\|"week"\|"month"\|"year", duration?: "short"\|"medium"\|"long"}` (default `videos`, page 0, 20 per page; `sort`/`uploaded`/`duration` only with `videos`, see below) | `{items: [Track], collections: [Collection], next_page?: int}` (videos → items; channels → `channel`, playlists → `yt_playlist` collections) |
| `home` | — | `{sections: [Section]}` |
| `liked_songs` | `{limit?}` | `{items: [Track]}` |
| `library_playlists` | — | `{items: [Playlist]}` |
| `playlist` | `{id, limit?}` (limit default 200; "LM" = Liked Music) | `{playlist: Playlist, items: [Track]}` (first `limit` tracks) |
| `rate_song` | `{video_id, rating: "like"\|"dislike"\|"indifferent"}` | `{}` |
| `create_playlist` | `{title, description?, privacy?: "PRIVATE"\|"UNLISTED"\|"PUBLIC"}` | `{id}` |
| `add_playlist_items` | `{playlist_id, video_ids: [str]}` | `{}` |
| `remove_playlist_items` | `{playlist_id, video_ids: [str]}` | `{}` (core resolves set_video_id) |
| `add_history_item` | `{video_id}` | `{}` (also when YouTube gives no tracking URL: nothing to report) |
| `radio` | `{video_id, playlist_id?}` | `{playlist_id, tracks: [Track]}` (YouTube Music "Start radio" from `video_id`, up to ~25 tracks; the seed and repeated ids are dropped; `playlist_id` is never null. More: call again with the queue's last track id and this `playlist_id`) |
| `extract_audio` | `{video_id, mode?: "auto"\|"fast"\|"ytdlp"}` | `StreamInfo` |
| `download_start` | `{source: "youtube", video_id}` or `{source: "rss", episode: Episode}` | `DownloadJob` |
| `download_status` | `{job_id}` | `DownloadJob` |
| `downloads_list` | — | `{items: [LocalTrack]}` |
| `audit_downloads` | `{once?: bool}` (see DOCS-api-downloads.md) | `{skipped: bool, checked: int, redownloaded: int, retagged: int, flagged: int}` (counts are always present; all 0 when `skipped`) |
| `downloads_shrink` | — | `{started: bool}` (see DOCS-api-downloads.md) |
| `rss_search` | `{query}` | `{items: [Feed]}` |
| `rss_subscribe` | `{feed_url}` | `{feed: Feed}` |
| `rss_unsubscribe` | `{feed_url}` | `{}` |
| `rss_subscriptions` | — | `{items: [Feed]}` |
| `rss_episodes` | `{feed_url, refresh?: bool}` | `{items: [Episode]}` |
| `sponsor_segments` | `{video_id}` | `{segments: [Segment]}` |
| `settings_get` | — | `Settings` |
| `settings_set` | any subset of `Settings` (`sponsor_categories` may be partial) | `Settings` |
| `queue_get` | — | `{snapshot?: object}` (the player queue `queue_set` last stored; `null` when none or unreadable) |
| `queue_set` | `{snapshot: object}` | `{}` (replaces the stored snapshot) |
| `position_get` | `{key}` | `{position_ms?: int}` (the resume point `position_set` stored for `key`; `null` when none) |
| `position_set` | `{key, position_ms?: int}` | `{}` (`null` or `0` clears `key`) |

Downloads power-user view (local, never gated by `youtube_available`):

| method | params | result |
|---|---|---|
| `delete_local` | `{paths: [str]}` (non-empty) | `{deleted: int, freed_bytes: int}` |
| `downloads_view_get` | — | `{view?: object}` (what `downloads_view_set` stored last; `null` when none or unreadable) |
| `downloads_view_set` | `{view: object}` | `{}` (replaces the stored view) |

Search metadata (`video_details`, how `search_youtube` pages, sorts and
filters): [DOCS-api-search.md](DOCS-api-search.md).

`artist_section` lists: `songs` = the artist's whole "Songs" playlist,
`albums`/`singles` = `get_artist_albums` without a limit, `videos` = the
whole videos playlist, `playlists`/`related` = the page's shelf, `collabs` =
tracks crediting `artist_id` together with at least one other artist, from
the songs list plus a songs search on the artist's name (deduped by
`video_id`). An unknown artist/channel is `not_found`.

`extract_audio` tries a direct InnerTube `/player` request first (clients
`visionos`, then `android_vr`; ~60 ms) and falls back to yt-dlp when that
yields no playable audio URL; a live video answers its HLS manifest with
`live: true`. `mode` (default `auto`): `fast` = InnerTube only (speculative
prefetch: a miss is an `extract_failed`, never a 20 s yt-dlp run), `ytdlp` =
skip InnerTube (the retry after a player rejected the fast URL). HTTP 429 or a
bot check pauses InnerTube for 5 minutes (`fast` answers `extract_failed`
"rate limited ..." at once, `auto` goes straight to yt-dlp). Each extraction
is timed and handed to the host's latency sink (`{side:"core", event:"extract",
video_id, path, mode, ms, ok|error}`).

The core tests each stream. A bad one gets a new visitor.

Audio track (both paths and downloads share `tunedeck_core/audiotrack.py`):
every audio format's `acont` xtag (googlevideo URL `xtags=` or the InnerTube
`xtags` protobuf) decides; `audioIsDefault` is ignored (the AI dub is often
the default). Order: `original` (non-DRC first) > untagged format of a
single-track video > human `dubbed`/`secondary` > untagged format of a
multi-track video > `descriptive` > `dubbed-auto`. A client offering only
banned tracks (`descriptive`, `dubbed-auto`) is an InnerTube miss: the next
client, then yt-dlp, are tried (yt-dlp gets the classifier as its `format`
callable; downloads take m4a only). Only when nothing else exists is the dub
played/downloaded, with `ai_dub: true`. Every StreamInfo answer and every
YouTube download also logs `{side:"core", event:"audio_track", video_id,
path: "innertube"|"ytdlp"|"download", chosen, offered: [{itag, acont, lang,
track_id, default, drc, filesize}], ai_dub}` (`chosen` has the same shape as an
`offered` entry; null with `offered: []` for live HLS; `filesize` = YouTube's
byte size of that format, null when unknown).

Titles (no auto-translations): YouTube machine-translates video titles and
channel names; InnerTube, yt-dlp and ytmusicapi return the translation and no
request option is known to stop it. So `extract_audio` (looked up in parallel
with the extraction) and every YouTube download correct the title from
`GET https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=<id>&format=json`
(`title`, `author_name`; successes cached 6 h). oEmbed answers 401 when the
uploader disabled embedding. Then the core sends its own InnerTube `/player`
request (first default client) with no `hl` field: yt-dlp cannot, it always
forces `hl` (`en`, or extractor arg `lang`, which only picks another
translation). It takes `videoDetails.title`, else
`microformat.playerMicroformatRenderer.title`, and logs `{side:"core",
event:"title_original", video_id, ok: true, source: "player_nohl",
oembed_error, details_title, microformat_title}` (both candidates until a phone
probe shows which is the uploader's; this request never starts the InnerTube
cooldown). If that fails, the core asks yt-dlp for the video's metadata, reads
the video's own language from its audio formats (the "original" track, else the
default one, else the original-caption language) and, unless it is English,
asks again with extractor arg `lang=<that language>` (a translation into the
video's own language is the original); unknown language = miss. Logged with
`source: "ytdlp_lang"` and its `title`. If that fails too and the host passed
config key `youtube_api_key`,
the core asks the Data API v3
`GET https://www.googleapis.com/youtube/v3/videos?part=snippet&id=<id>&key=<key>`
(`snippet.title`, `snippet.channelTitle`: the creator's own; no `hl`, so no
`localized`) and logs the same event with `source: "data_api"`. A failed lookup
(every source) never fails the play or download: it keeps the
extractor's title and logs `{side:"core", event:"title_original", video_id,
ok: false, error}`. List rows (search,
channel, browse, artist, home, radio) are not corrected. `audit_downloads` (below)
rewrites existing downloads' title tag and downloads.json entry to the original.

With `youtube_available` false, each YouTube or YouTube Music call gives `youtube_unavailable`.
It sends nothing on the net.

`delete_local` and the persisted state (`downloads_view_*`, `queue_*`,
`position_*`): [DOCS-api-state.md](DOCS-api-state.md).

[DOCS-api-downloads.md](DOCS-api-downloads.md) holds `audit_downloads`, `downloads_shrink`, `sponsor_segments` and the shared copies.
