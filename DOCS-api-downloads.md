# How the tunedeck core API keeps downloads

[DOCS-api.md](DOCS-api.md) holds the rest of the core API.

`audit_downloads` checks each YouTube download in downloads.json once more.
It skips RSS and `local` files.
The call gives its counts at the end of the pass. A pass takes a few seconds or some minutes.
The host runs each call on its own thread.
The pass takes one track at a time, in four steps:

1. A stored `acont: "original"` is fine, so the pass sends no request.
   A stored null `acont` does not prove one track.
   The check also stores null for a format with no tag.
   A video with more tracks can have such a format.
   So those tracks get step 2.
2. The pass asks InnerTube `/player`, with the `extract_audio` clients.
   If no format there has an `acont` or `audioTrack`, the video has one track.
   Then the pass marks the track `ok` and stores its fields.
   The stored `acont` or `audio_track_id` can prove more tracks, though.
   In that case the pass moves the track to step 3.
3. Else `yt-dlp` lists the formats, with the m4a check of a download.
   It does not download the file.
   - Case one: the best track has `dubbed-auto`.
     The file, less its tags (see below), has the dub's `filesize`.
     Then the track gets `flagged`.
     It stores the fields, and it sets `ai_dub` to true.
     It logs an `audio_track` event with `path: "audit"`.
     It does not download the file again: that would get the same dub.
   - Case two: the best track has `dubbed-auto`, but the file has some other size.
     The pass treats a size that no one knows the same way.
     Then the track gets `unknown`.
     The file may not hold that dub.
     So the pass does not flag, store or get a thing.
   - Case three: `yt-dlp` shows one track in the video.
     Or the file, less its tag box, has the `filesize` of its format.
     `tag_m4a` adds that box, `moov.udta.meta`.
     Then the pass marks the track `ok` and stores its fields.
   - In each other case, the pass gets the track once more.
     It does the same for a size that no one knows.
     The pass puts the new file in a scratch folder in `state_dir`.
     It tags the file like each download and logs an `audio_track` event.
     That event has `path: "download"`.
     Then it swaps the old file for the new file, in one step.
     The file keeps its path and its downloads.json entry.
     If that download fails, the pass keeps the old file and entry.
4. The same pass also writes the title tag.
   `retagged` counts the titles that changed.

Some things fail the sound check: a net error or a `yt-dlp` error.
A full disk in the swap fails it too.
That track gets `failed`, and still gets step 4.
A rate limit stops the pass.
An InnerTube HTTP 429 or bot check sets the rate limit.
The InnerTube 429 also starts its 5 minute cooldown.
A cooldown that still runs does the same.
A bot check or a 429 from `yt-dlp` does the same.
That track gets `failed`, and each track after it gets it too.
The pass sends them no request: no `yt-dlp` and no oEmbed.
The core runs one pass at a time.
A second call waits out the first one.
After that, a `once` call skips the pass.
Each track logs this line:

```
{side:"core", event:"audit", video_id,
 outcome: "ok"|"redownloaded"|"flagged"|"unknown"|"failed", error?}
```

The `unknown` tracks have no count of their own, but `checked` counts them.

The host sets `once: true` for the run that starts on its own.
The host starts that run after `ytdlp_update`.
With it, the call first checks the `state_dir/audit_v1.done` file.
If that file is there, the call gives `{skipped: true}` at once.
Each count then holds 0.
It then leaves each file as it is.
The core writes that file after each pass that hit no rate limit.
A track that fails does not block it.
Else one bad file would run the audit at each launch.
The key on the Settings page sends no `once`.
So it runs a pass each time, with `skipped` false.
The call needs `youtube_available`.

`downloads_shrink` starts a job that keeps each download in 10 MB.
Here 10 MB means 10,000,000 bytes. The call ends at once and lets the job run.
The call sets `started` to false when the host has no `shrink` hook.
It also sets it to false while a job runs.
That job checks the files once more at its end.
The host calls it at each launch, and each new download calls it too.
On Android, the `ShrinkService` keeps the app up while the job works.
The app ends it a minute after the last file.
Without it, Android stops the app 90 seconds after you leave it.
The job works on up to four files at once, the big ones first.
It takes half the cores, so play and the UI keep the rest.
It takes a file that cannot fit in 10 MB after all the rest.
It takes each file of more than 10 MB with no `shrunk_from` and no `shrink_error`.
The host writes the sound of that file as Opus in an MP4 (`.m4a`).
The rate fills 9,700,000 bytes, less the tags, for the length of the file.
The rate takes steps of 400 bps, from 6 to 96 kbps.
Below 40 kbps the file gets one track (mono).
The host takes 16 kHz below 12 kbps, 24 kHz below 24 kbps, and else 48 kHz.
At 6 kbps, a file of more than 3.5 hours still needs more than 10 MB.
The new file gets the old tags.
It must last as long as the old file, give or take 2 % or 5 seconds.
It must take less space, too.
It takes the old file's place only if that file did not change.
The list of downloads must still hold the old file, too.
An `.m4a` keeps its path. The host names each other file `<stem>.m4a`.
The host drops its old shared copy through `delete_exports`.
The entry keeps its `added_at`.
It sets `shrunk_from` to the old size, less its tag box.
`audit_downloads` checks `shrunk_from` in place of the new size.
A fail sets `shrink_error`, and the job does not try that file again.
The host calls `files_changed` for each new small file.
A fresh download by `audit_downloads` clears both fields.
Each file logs this line (`on` says which side made the new file):

```
{side:"core", event:"shrink", file, from_bytes, to_bytes?, bitrate?, on?:"pc"|"phone",
 outcome:"ok"|"changed"|"deleted"|"failed", error?, ms}
```

The PC can do the work for the phone.
The user sets `encoder_url` (Settings) to `http(s)://host:port`, or `""` for none.
`encoder_token` holds its key; the core trims both.
Each of the two holds up to 500 signs.
The PC runs `desktop/tunedeck_desktop/encoder.py` (`desktop/install_encoder.sh`).
The core sends the key in `X-Tunedeck-Token` on each call.
The core asks `GET /health` first and waits up to two seconds.
With no word back, the phone does the work, as above.
Else the phone sends the file to the PC in 4 MB parts.
Then it waits, and then it gets the new file.
The phone can pick up each step where it stopped.
The PC tells the phone how much of the file it holds.
The PC keeps each job on disk.
It writes the sound in parts of ten minutes.
So a stop costs one part at most.
The phone gets the file with `Range` into `<file>.shrink.part`.
The core makes the job's key from the size and the plan.
The key takes in the first and last MB, too.
So when the phone starts again, the next pass finds the same job.
The phone does the job when the PC fails it.
It does it too when the PC stops for two minutes.
The phone checks the new file just as above.
The core calls `shrink_hold(True)` while it waits on the PC, and then `False`.
On Android, that call keeps `ShrinkService` up.
The PC drops a job 7 days after its last use.

On Android, MediaStore gets a copy of each new download in `Music/tunedeck/`.
The core gives only the `path` that the app keeps for its own use.
When the file's size or time stamp moves, the host writes the copy again.
It then writes the same MediaStore row once more, and makes no second row.
Each job calls this step at its end.
An `audit_downloads` pass that got or tagged a file calls it too.
Both call it through the `files_changed` hook of the host.

`sponsor_segments` asks the SponsorBlock API with a short hash (`<prefix>`).
The core sends just the first 4 hex signs of `sha256(video_id)`:

```
GET https://sponsor.ajay.app/api/skipSegments/<prefix>?categories=[all 11]&actionTypes=["skip","mute","full","poi","chapter"]
```

The core keeps the parts of the list for that one video.
A 404 means no segments: the call gives `[]` and no error.
A failed link gives `network`.
The core keeps each list in RAM, and `[]` too.
When a YouTube download ends, the core writes its list to
`<downloads_dir>/<video_id>.sponsor.json`.
The core reads that file first.
It asks the net only when it lacks that file.
So a download skips the same segments with no net.
A SponsorBlock fail does not fail the download.
The core keeps the settings in `<state_dir>/settings.json`.
