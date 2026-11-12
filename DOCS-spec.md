# SPEC: tunedeck — own YouTube Music / Metrolist alternative

Living document. Agreed with kuhy 2026-10-16 (Q1–Q15, then `override`).

## Goal & success criteria

- **What & why:** a Metrolist replacement kuhy owns, whose extraction always
  runs the newest yt-dlp `master` build so YouTube-side breakage is fixed the
  day upstream fixes it. Music + audio-only playback of ANY YouTube video +
  RSS podcasts, streamed or downloaded, with a real YouTube Music login.
- **Done when (Android, Pixel 23181JEGR08034, during a workout window —
  googlevideo is blocked outside workouts by design):**
  1. Log in to YouTube Music; Liked songs list loads.
  2. Liking a track in tunedeck shows as liked on music.youtube.com.
  3. A non-podcast YouTube video (search tab "YouTube") plays audio-only with
     the screen off for 5 min (media notification present).
  4. A downloaded track plays in airplane mode.
  5. An RSS episode (feed added via URL or iTunes search) plays.
  6. Settings → yt-dlp version == `gh api repos/yt-dlp/yt-dlp-master-builds/releases/latest --jq .tag_name`.
- **Desktop:** checks 5 + local-file playback only (Q16 = a).
- **Interim judge:** emulator-5584 (x86_64, Android 16) has YouTube network
  access; every networked flow is verified there first.

## Architecture

One Python core, two hosts. Flutter = UI + playback only, behind one Dart
`Backend` interface.

| Layer | Android | Desktop |
|---|---|---|
| Host | Chaquopy (newest Python it supports, >= yt-dlp `requires-python`) | Python wrapper venv, local HTTP on 127.0.0.1 |
| Flutter ↔ core | MethodChannel | HTTP/JSON (web build, CORS-free via wrapper) |
| yt-dlp | `master` zipapp downloaded at runtime to filesDir, put on `sys.path` | `pip install -U` from git master at launch (NOT in requirements) |
| JS runtime (EJS) | QuickJS-NG static binary in jniLibs as `libqjs.so` | deno (pacman, via install.sh) |
| Library read/write | ytmusicapi, browser/cookie auth | same |
| RSS | feedparser + iTunes Search API | same |
| Playback | just_audio + audio_service (yt-dlp http_headers forwarded) | just_audio web; wrapper proxies googlevideo if needed |
| Downloads | app-private, then copied to `Music/tunedeck/` via MediaStore (Kotlin) | `~/data/music/tunedeck/` |
| Cookies | Android Keystore-encrypted | 0600 file in the wrapper's state dir |

- **Login:** in-app Google login (Android WebView; desktop: wrapper-launched
  Chrome with its own `--user-data-dir` and `--password-store=basic`),
  cookies captured and handed to yt-dlp + ytmusicapi.
- **Writes:** like/unlike, playlist create/add/remove, play history.
- **Search:** two tabs — YouTube Music catalogue, all of YouTube (audio-only).
- **Divergence from Q11:** downloads are `.m4a` (AAC) tagged with mutagen MP4
  + cover art, not `.opus`: YouTube Opus is WebM-contained and cannot be
  tagged without ffmpeg, which is not bundled on Android.
- **yt-dlp stays out of every manifest** — fetched at runtime on both
  platforms, so the dependency-freshness gate never sees it (kuhy chose
  bleeding-edge `master` on purpose). Everything else: exact pins, newest stable.

## Tech stack

Flutter 3.50.0 (pin in `.fvmrc`), very_good_analysis, just_audio,
audio_service; Kotlin + Chaquopy; Python 3.14 (desktop); ytmusicapi,
feedparser, mutagen, certifi, brotli, websockets (exact pins).

## Commands

```bash
flutter analyze --fatal-infos
flutter test --coverage
python -m pytest -q core/tests            # shared Python core
flutter build apk --debug                 # Android (watch the 60 s action cap)
~/.claude/scripts/phone_deploy.sh         # see phone-deploy skill
```

## Project structure

- `lib/` — Flutter UI; `lib/backend/` the `Backend` interface + 2 impls.
- `core/tunedeck_core/` — shared Python (ytdlp_runtime, ytmusic, rss, tagging).
- `core/tests/` — pytest, network calls faked; live checks marked `live`.
- `android/` — Chaquopy config, Kotlin channel, MediaStore copy, jniLibs/qjs.
- `desktop/` — wrapper server, install.sh, Chrome launcher, PKGBUILD later.
- `test/` — Flutter tests.

## Style / git / boundaries

- Match `~/src/restaurant-rater` layout; 250-line file cap; md namespaces.
- Work on `main`; commit via `~/.claude/scripts/finish_auto.sh`; private repo
  `kuhyx/tunedeck`; CI + APK release workflow; install-contract gate;
  dependency-freshness gate; family launcher icon (app-icon skill).
- ✅ always: tests first, emulator verification, focus-owner allowlist entry
  for `com.kuhy.tunedeck` (Metrolist tiers, NOT lockdown) in phone-focus-mode.
- ⚠️ ask: anything touching hosts-blocker / Rethink / workout mode.
- 🚫 never: commit cookies, bypass the YouTube network blocks, uninstall or
  wipe app data on the Pixel.

## Open questions

- (resolved Q16 = a, 2026-10-16) Desktop = RSS + local files only. This PC's
  `/etc/hosts` blocks YouTube; the wrapper must NOT bypass it. YouTube
  features (search/login/stream/YT download) are hidden on desktop; the
  wrapper reports `youtube_available: false`. Desktop done = add RSS feed,
  play episode, download episode, play a local file from `~/data/music/tunedeck/`.

## Findings

- (core, 2026-10-16) ytmusicapi 1.12.3 only treats headers as browser auth
  when an `authorization: SAPISIDHASH …` header is already present. Without
  it, it assumes OAuth and raises. The core derives that hash from
  `__Secure-3PAPISID` and moves that cookie to the front, because ytmusicapi
  reads it with `SimpleCookie`, which stops at the first illegal token.
  Building an authed client costs one network GET (visitor id), so it is lazy
  and gated.
- ytmusicapi gaps vs DOCS-api.md: `remove_playlist_items` needs `setVideoId`
  (the core resolves it via `get_playlist`), and `add_history_item` needs the
  `get_song()` dict (2 calls). Non-song search hits come back as
  `collections` and are opened with `browse` (get_album / get_artist /
  get_playlist / get_podcast). Tracks without a `videoId` are dropped
  everywhere. Podcast episode lengths ("25 min") are parsed to seconds. ytmusicapi cannot search all of YouTube or return stream URLs; yt-dlp
  does both.
- Cookies reach yt-dlp in memory (`ydl.cookiejar`) and are never written to
  disk by the core unless the host passes `cookies_path` (desktop: 0600 file).
  Hosts configure via `api.configure(dict)` / `configure_json(str)`, which is
  not a contract method. The JSON-string bridge is `api.call_json`.
- The yt-dlp-ejs scripts are a separate package (`yt_dlp_ejs`). If the master
  zipapp does not bundle them, the host passes `remote_components:
  ["ejs:github"]`. `ytdlp_update` downloads the `yt-dlp` asset of
  `yt-dlp-master-builds` latest into `ytdlp_path` and reloads it.
- Chaquopy 17.1.0 (2026-10-12) supports Python 3.10–3.15. The core is
  written for and tested on 3.14 (it should also run on 3.15). Per this SPEC,
  Android uses the newest Python Chaquopy supports (3.15), provided Chaquopy
  ships native wheels for that version (check brotli).
- `downloads_list` returns the core's own downloads (index in state_dir) first,
  then every other m4a/mp3/opus/ogg/flac/wav under downloads_dir (recursive)
  as `source: "local"`, tagged via mutagen with the filename stem as fallback.

## Findings

- (2026-10-16, Android host spike) Chaquopy 17.1.0 = Python 3.10-3.15, AGP
  7.3-9.4; app runs **Python 3.15.0** (yt-dlp master `requires-python >=3.10`).
  buildPython must be 3.15 too: uv-installed here, set via
  `chaquopy.buildPython` in `android/local.properties` because the flutter
  wrapper strips `~/.local/bin` from PATH; CI uses setup-python 3.15.
- **brotli is not bundled on Android**: no Android wheel exists for cp315
  (PyPI 1.2.0 ships none, Chaquopy's index stops at Brotli 1.1.0 cp313) and
  Chaquopy 17 is binary-only. yt-dlp treats brotli as optional. Desktop pins
  it normally (`core/requirements.txt`).
- **Upstream QuickJS-NG static binaries do not run in an app**: SIGSYS
  (exit -31) is proven; the cause is likely that musl on
  x86_64 issues legacy `open`/`access`/`readlink` (host strace), which the app seccomp
  filter rejects before any output.
  `scripts/build_qjs_android.sh` builds v0.17.0 statically against Bionic
  with the NDK instead (no INTERP, no DT_NEEDED; `file` still says
  "dynamically linked" because upstream links with `--export-dynamic`).
- yt-dlp option is `js_runtimes={"quickjs": {"path": <nativeLibraryDir>/libqjs.so}}`;
  the master zipapp already contains `yt_dlp_ejs`, so no remote components.
- `adb shell` on the emulator has no curl/TLS client, so the "first bytes"
  check fetches the googlevideo URL in-app (debug-only SelfTestReceiver,
  HttpURLConnection, returned headers + `Range: bytes=0-1023`).

## Findings (integration, 2026-10-16)

- **Downloads: app-private copy stays the listed one.** `downloads_list` is
  unchanged; after each finished job the Chaquopy host calls Kotlin, which
  copies every not-yet-exported core download into `Music/tunedeck/` via
  MediaStore (`IS_PENDING` while writing, once per path). Reason: plays
  offline, needs no storage permission, and the core stays platform-free.
  Android < 10 skips the export (no `RELATIVE_PATH`).
- **Cookies on Android:** AES-256-GCM under an Android Keystore key
  (`CookieVault.kt`), saved when `auth_set_cookies` succeeds, deleted on
  `auth_logout`, passed decrypted to the core at start-up. `cookies_path`
  (plaintext 0600) is desktop-only.
- **One yt-dlp updater:** the spike's checksum moved into the core
  (`ytdlp_update.py` verifies `SHA2-256SUMS`); the spike's
  `yt-dlp-<tag>.zip` is adopted as `yt-dlp.zip` on first start. A
  shared/exclusive lock keeps extractions off a zipapp being swapped.
- **Google sign-in in the WebView: open risk.** With the Chrome UA,
  accounts.google.com loads the sign-in form (`check_android_e2e.sh login`).
  Submitting a made-up `@example.com` identifier (`login_probe`) first got
  "Couldn't find this account", but the same probe minutes later got
  "This browser or app may not be secure". Google's check is risk-based, and
  the WebView still announces itself in client hints / `X-Requested-With`
  even with the Chrome UA string. Only kuhy's real account on the Pixel can
  settle it; if blocked, try the default WebView UA (Metrolist's choice) and
  disabling `X-Requested-With` via androidx.webkit before anything bigger.
- **Web token:** read from `#token=` before `runApp`, kept in sessionStorage,
  stripped from the address bar with `history.replaceState`.

## Findings (SponsorBlock + auto-download, 2026-10-16)

- **Settings live in the core** (`settings.json` in state_dir, `settings_get`
  / `settings_set`), not shared_preferences: one store for both hosts, no new
  dependency, and the web build keeps them when the wrapper changes port.
- **A downloaded copy always wins** over streaming (`LocalLibrary` keyed by
  `video_id` / `guid`). Consequence: once `jNQXAC9IVRw` is downloaded, the
  e2e `play` phase plays the file (its PASS line prints the source), so
  screen-off *streaming* is only exercised by a not-yet-downloaded track.
- **SnackBars with an action persist by default** in Flutter 3.47:
  "Skipped Sponsor · Undo" needs `persist: false` or it never goes away.

## Findings (playback latency, 2026-10-17)

- **Where the 20 s went** (emulator-5584, `scripts/latency_report.sh`, 5 cold
  taps, yt-dlp only): tap -> audible p50 8.5 s = `extract_audio` 6.4-7.5 s +
  ExoPlayer open 1.3-1.9 s; a prefetched URL still took 1.4-1.6 s (the open,
  not the extraction); a downloaded track 150-184 ms. The phone's yt-dlp is
  ~3x slower than the emulator's, hence the ~20 s seen there.
- **InnerTube client: `visionos`, then `android_vr`.** Read from yt-dlp
  master's `INNERTUBE_CLIENTS` (2026.10.10): `visionos` is its own JS-less
  default (`_DEFAULT_JSLESS_CLIENTS`) and has no GVS PO-token policy;
  `android_vr` (1.65.10) also returned plain URLs that played, despite the
  comment about 403s since 2026.08.17. Probed from the emulator: `ios` (no
  plain URL), `mweb`/`tv`/`tv_*` (UNPLAYABLE "page needs to be reloaded"),
  `web_embedded`/`web_safari` (unavailable), `web_creator` (LOGIN_REQUIRED).
  Client definitions come from the loaded yt-dlp when its youtube extractor is
  imported, else the pinned copy in `innertube_clients.py`. A response is used
  only with playability OK and a plain `url` without an `n` param (those are
  throttled without JS); live = `hlsManifestUrl`. Everything else falls back to
  yt-dlp. URLs need the client's own User-Agent (returned in `headers`);
  verified by `check_android_host.sh extract` (HTTP 206), a 30 s play, and a
  seek to 2:00.
- **A request with no visitor id is bot-checked** ("Sign in to confirm you're
  not a bot"); its answer carries a `visitorData`, and the same request sent
  as that visitor is accepted. The core serialises the first request and
  retries it once with the visitor id; a second bot check or HTTP 429 pauses
  InnerTube for 5 minutes (prefetch then fails at once, a tap goes to yt-dlp).
- **ExoPlayer, not the network, was the floor.** The default load control
  waits for 2.5 s of audio before it starts; 250 ms (`JustAudioEngine.fastStart`)
  cut the open from ~1.4 s to ~0.5 s. Prefetched streams are additionally
  opened in up to three paused players (`JustAudioEngine.preload`); a tap
  swaps one in. A pre-connect from Kotlin to the stream host (shared
  HttpURLConnection pool) did not help and was dropped.
- **Result, emulator-5584, debug APK, auto_download off** (5 cold / 6
  prefetched / 5 local taps): cold p50 600 ms (p90 635), prefetched p50 1 ms
  (rows visible >= 3 s before the tap; sooner, the tap waits for the paused
  player to finish opening), local p50 29 ms. "Audible" = first playhead tick
  that advanced while playing, back-dated by the advance; it excludes the
  AudioTrack output latency (tens of ms). Extraction itself: InnerTube p50
  60 ms, yt-dlp 6-7 s.
- **Rate-limit budget** (all in `StreamPrefetcher`): only shown rows get a
  speculative request, fast path only; first 3 of a batch, <= 2 in flight,
  <= 15 starts per 5 min, each id once per 5 h, a failed id rests 10 min,
  every speculative start pauses 5 min after 429 / bot check; the next queue
  item is prefetched with the full (yt-dlp fallback) path as before.
- `latency.jsonl` lives in `files/` (read with `run-as`, debug builds) and in
  `/sdcard/Android/data/<pkg>/files/` (readable on release builds too).
- **SponsorBlock notice spam, root cause:** `_load` does not stop the engine,
  so the previous track keeps playing for the whole resolve (seconds) while
  the new item's segments (answered in ~0.3 s) arrive; `SponsorSkipper` then
  checked the OLD source's playhead against the NEW item's segments (seek +
  notice on the old audio, again when the new one reached the section).
  Fixed by ignoring ticks while `handler.resolving`. Secondary: a skipped
  segment was forgotten as soon as the playhead left it, so a player landing
  short of the seek target, or overlapping non-music submissions, announced
  the same skip again; skips are now chained (one seek, one notice) and a
  short landing re-seeks silently (max 2). Device check: fresh process,
  `check_android_e2e.sh sponsor` -> `skips 1`.

## Deploy time (accepted 2026-11-11)

`scripts/deploy.sh` finishes in about 40 s when the tree is cached and the
inputs are unchanged apart from a versionCode bump, and 70-80 s cold or after
a Dart change. Under 60 s would need R8 code shrinking off or a fixed
versionCode in the shared `phone_deploy.sh`; both were declined. R8 reruns on
every deploy because each one bumps the versionCode in the packaged manifest.
