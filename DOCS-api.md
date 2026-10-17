# tunedeck core API contract

The single surface between Flutter and the Python core
(`tunedeck_core.api.call(method, params) -> dict`). Android carries it over
the `tunedeck/core` MethodChannel (`call(method, paramsJson) -> json`),
desktop over `POST /api/call {method, params}`. The Dart mirror is
`packages/tunedeck_backend`. Change both sides together.

Every result is a JSON object. Failures are
`{"error": {"code": <code>, "message": str}}` with code one of
`youtube_unavailable`, `not_logged_in`, `network`, `extract_failed`,
`bad_params`, `not_found`, `internal`.

## Shapes

- **Track** `{video_id, title, artists: [str], artist_ids: [str?], album?, duration_s?, thumbnail?, liked?, set_video_id?, channel_id?, live?: bool}`
  (`artist_ids` is parallel to `artists`, `null` where YouTube Music gave no id; open with `artist`.
  `channel_id` = the uploading YouTube channel, set on every all-of-YouTube row; open with `channel`.
  `live` = a stream that is live right now)
- **Playlist** `{id, title, count?, thumbnail?}`
- **Collection** `{browse_id, kind: "album"|"artist"|"playlist"|"podcast"|"channel"|"yt_playlist", title, subtitle?, thumbnail?}` (non-song hits; `artist` opens with `artist`, `channel` with `channel`, everything else with `browse`)
- **ArtistSection** `{key: "songs"|"albums"|"singles"|"videos"|"playlists"|"related"|"collabs", title, items: [Track], collections: [Collection], more: bool}` (`more` = `artist_section` returns a longer list than this preview)
- **ArtistPage** `{id, name, thumbnail?, subscribers?, sections: [ArtistSection]}`
- **Section** `{title, items: [Track]}`
- **StreamInfo** `{url, headers: {str: str}, title, duration_s?, thumbnail?, mime?, live?: bool, source?: "innertube"|"ytdlp"}` (`live` = HLS manifest of a running stream; `source` = which extractor answered, for latency logs)
- **Feed** `{url, title, author?, artwork?}`
- **Episode** `{guid, feed_url, title, published?, duration_s?, audio_url, mime?}` (`published` ISO-8601)
- **LocalTrack** `{path, title, artist?, album?, duration_s?, source: "youtube"|"rss"|"local", video_id?, guid?}` (`local` = any audio file found in the downloads dir that the core did not download itself; `video_id` set for YouTube downloads, `guid` = the episode guid for RSS ones, so the app can find the local copy of what it plays)
- **Segment** `{category, action_type: "skip"|"mute"|"full"|"poi"|"chapter", start_s, end_s, uuid, description?}` (SponsorBlock; `start_s`/`end_s` are float seconds; `category` one of `sponsor`, `selfpromo`, `interaction`, `intro`, `outro`, `preview`, `filler`, `music_offtopic`, `exclusive_access`, `poi_highlight`, `chapter`; `description` = chapter name)
- **Settings** `{auto_download: bool, sponsorblock: bool, sponsor_categories: {<category>: bool}}` (all 11 categories always present; everything defaults to `true`)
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
| `search_youtube` | `{query, filter?: "videos"\|"channels"\|"playlists"}` (default `videos`) | `{items: [Track], collections: [Collection]}` (videos → items; channels → `channel`, playlists → `yt_playlist` collections) |
| `home` | — | `{sections: [Section]}` |
| `liked_songs` | `{limit?}` | `{items: [Track]}` |
| `library_playlists` | — | `{items: [Playlist]}` |
| `playlist` | `{id, limit?}` (limit default 200; "LM" = Liked Music) | `{playlist: Playlist, items: [Track]}` (first `limit` tracks) |
| `rate_song` | `{video_id, rating: "like"\|"dislike"\|"indifferent"}` | `{}` |
| `create_playlist` | `{title, description?, privacy?: "PRIVATE"\|"UNLISTED"\|"PUBLIC"}` | `{id}` |
| `add_playlist_items` | `{playlist_id, video_ids: [str]}` | `{}` |
| `remove_playlist_items` | `{playlist_id, video_ids: [str]}` | `{}` (core resolves set_video_id) |
| `add_history_item` | `{video_id}` | `{}` |
| `extract_audio` | `{video_id, mode?: "auto"\|"fast"\|"ytdlp"}` | `StreamInfo` |
| `download_start` | `{source: "youtube", video_id}` or `{source: "rss", episode: Episode}` | `DownloadJob` |
| `download_status` | `{job_id}` | `DownloadJob` |
| `downloads_list` | — | `{items: [LocalTrack]}` |
| `rss_search` | `{query}` | `{items: [Feed]}` |
| `rss_subscribe` | `{feed_url}` | `{feed: Feed}` |
| `rss_unsubscribe` | `{feed_url}` | `{}` |
| `rss_subscriptions` | — | `{items: [Feed]}` |
| `rss_episodes` | `{feed_url, refresh?: bool}` | `{items: [Episode]}` |
| `sponsor_segments` | `{video_id}` | `{segments: [Segment]}` |
| `settings_get` | — | `Settings` |
| `settings_set` | any subset of `Settings` (`sponsor_categories` may be partial) | `Settings` |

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

When `youtube_available` is false, every YouTube/ytmusic method returns
`youtube_unavailable` without touching the network. On Android the host
copies a finished download into `Music/tunedeck/` via MediaStore; the core
only reports the app-private `path`.

`sponsor_segments` uses SponsorBlock's hashed-prefix API: only the first 4
hex digits of `sha256(video_id)` are sent
(`GET https://sponsor.ajay.app/api/skipSegments/<prefix>?categories=[all 11]&actionTypes=["skip","mute","full","poi","chapter"]`)
and the answer is filtered to the video. A 404 means no segments (`[]`, not
an error); a transport failure is `network`. Results (incl. `[]`) are cached
in memory; after a YouTube download finishes, its list is also written to
`<downloads_dir>/<video_id>.sponsor.json` and that sidecar is read before
the network, so offline playback of a download skips the same segments.
A SponsorBlock failure never fails the download. Settings live in
`<state_dir>/settings.json`.
