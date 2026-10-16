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

- **Track** `{video_id, title, artists: [str], album?, duration_s?, thumbnail?, liked?, set_video_id?}`
- **Playlist** `{id, title, count?, thumbnail?}`
- **Collection** `{browse_id, kind: "album"|"artist"|"playlist"|"podcast", title, subtitle?, thumbnail?}` (non-song search hits; open with `browse`)
- **Section** `{title, items: [Track]}`
- **StreamInfo** `{url, headers: {str: str}, title, duration_s?, thumbnail?, mime?}`
- **Feed** `{url, title, author?, artwork?}`
- **Episode** `{guid, feed_url, title, published?, duration_s?, audio_url, mime?}` (`published` ISO-8601)
- **LocalTrack** `{path, title, artist?, album?, duration_s?, source: "youtube"|"rss"|"local"}` (`local` = any audio file found in the downloads dir that the core did not download itself)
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
| `browse` | `{browse_id, kind}` | `{title, items: [Track]}` (album tracks, artist top songs, playlist tracks, podcast episodes) |
| `search_youtube` | `{query}` | `{items: [Track]}` |
| `home` | — | `{sections: [Section]}` |
| `liked_songs` | `{limit?}` | `{items: [Track]}` |
| `library_playlists` | — | `{items: [Playlist]}` |
| `playlist` | `{id, limit?}` (limit default 200; "LM" = Liked Music) | `{playlist: Playlist, items: [Track]}` (first `limit` tracks) |
| `rate_song` | `{video_id, rating: "like"\|"dislike"\|"indifferent"}` | `{}` |
| `create_playlist` | `{title, description?, privacy?: "PRIVATE"\|"UNLISTED"\|"PUBLIC"}` | `{id}` |
| `add_playlist_items` | `{playlist_id, video_ids: [str]}` | `{}` |
| `remove_playlist_items` | `{playlist_id, video_ids: [str]}` | `{}` (core resolves set_video_id) |
| `add_history_item` | `{video_id}` | `{}` |
| `extract_audio` | `{video_id}` | `StreamInfo` |
| `download_start` | `{source: "youtube", video_id}` or `{source: "rss", episode: Episode}` | `DownloadJob` |
| `download_status` | `{job_id}` | `DownloadJob` |
| `downloads_list` | — | `{items: [LocalTrack]}` |
| `rss_search` | `{query}` | `{items: [Feed]}` |
| `rss_subscribe` | `{feed_url}` | `{feed: Feed}` |
| `rss_unsubscribe` | `{feed_url}` | `{}` |
| `rss_subscriptions` | — | `{items: [Feed]}` |
| `rss_episodes` | `{feed_url, refresh?: bool}` | `{items: [Episode]}` |

When `youtube_available` is false, every YouTube/ytmusic method returns
`youtube_unavailable` without touching the network. On Android the host
copies a finished download into `Music/tunedeck/` via MediaStore; the core
only reports the app-private `path`.
