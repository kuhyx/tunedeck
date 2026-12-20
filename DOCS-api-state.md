# tunedeck core API: deletion and persisted state

Part of the core API contract ([DOCS-api.md](DOCS-api.md)).

`delete_local` deletes downloaded or found audio files and their
downloads.json entries. Every path must be one `downloads_list` shows (or a
downloads.json entry whose file is already gone) and must resolve inside
`downloads_dir` (no `..`, no symlink out); one bad path is `bad_params` and
nothing is deleted. A YouTube download's `<video_id>.sponsor.json` sidecar
goes with it. `deleted` counts files actually removed, `freed_bytes` sums
their sizes (a file already gone counts 0; its entry is still dropped) plus
the shared copies the host deleted. On Android, after the private files are
gone, the core's `delete_exports` host hook hands every requested path to
Kotlin, which deletes the `Music/tunedeck/` MediaStore row it exported for
that path: only the recorded row id, only while it is still in
`Music/tunedeck/` under the display name the app wrote, never a query-wide
delete. Rows this install inserted are its own, so no consent prompt; a row
it no longer owns (after a reinstall) or one the user moved or renamed is
left alone and counts 0. A failing hook never fails the call.

`downloads_view_get` / `downloads_view_set` keep the Downloads screen's
sort, kind filter and query across launches, opaque in
`<state_dir>/downloads_view.json` like the queue: `{query: str, sort:
"added"|"size"|"duration"|"title"|"artist", desc: bool, kinds: [str]}`.

`queue_get` / `queue_set` persist the player queue for the next launch (a
separate store because `settings_set` rejects unknown keys). The core keeps
the snapshot opaque in `<state_dir>/queue.json` (atomic write); its shape is
the app's `QueueSnapshot.toJson`: `{items: [{type: "youtube"|"episode"|"local",
...}], index, position_us, radio_tag?}` with `items` in play order and
`radio_tag` = the radio's `playlist_id` while a radio runs. Neither method
needs YouTube.

`position_get` / `position_set` keep per-item resume points so an episode or
long video continues where it stopped, also after another item played. `key`
is opaque to the core; the app uses its queue item id (`rss:<guid>`,
`yt:<video_id>`, `local:<path>`) and only stores RSS episodes and items over
20 minutes (music always starts at 0), clearing an item once it is finished.
The core keeps `{key: position_ms}` in `<state_dir>/positions.json` (atomic
write, an unreadable file reads as empty), most recently saved last, and drops
the oldest past 500 entries. Neither method needs YouTube.

The host may set `backup_dir`, a folder that a wipe of the app spares.
The core writes a copy of each state file to that folder.
Six files get this copy.
They hold your feeds, the queue, play spots and downloads.
At start the core reads the copy for each lost file.
The core keeps each file that is still there.
