# SPEC: tunedeck — own YouTube Music / Metrolist alternative

Living document. Agreed with kuhy 2026-10-16 (Q1–Q15, then `override`).

## Goal & success criteria

- **What & why:** a Metrolist replacement kuhy owns, whose extraction always
  runs the newest yt-dlp `master` build so YouTube-side breakage is fixed the
  day upstream fixes it. Music + audio-only playback of ANY YouTube video +
  RSS podcasts, streamed or downloaded, with a real YouTube Music login.
- **The phone must pass all of these checks:**
  1. Log in to YouTube Music; Liked songs list loads.
  2. Liking a track in tunedeck shows as liked on music.youtube.com.
  3. A non-podcast YouTube video (search tab "YouTube") plays audio-only with
     the screen off for 5 min (media notification present).
  4. A downloaded track plays in airplane mode.
  5. An RSS episode (feed added via URL or iTunes search) plays.
  6. Settings → yt-dlp version == `gh api repos/yt-dlp/yt-dlp-master-builds/releases/latest --jq .tag_name`.
- **Desktop:** the PC must pass check 5. It plays a local file.
  The PC plays YouTube too.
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
- **No download takes more than 10 MB.** On Android, a job finds each file
  that is too big. It writes the sound as Opus in the same `.m4a`.
  The file keeps its tags. The phone's own code does it (`AudioShrink.kt`).
  The rate fits the length. A two hour talk gets 9 kbit per second.
  A talk of more than three and a half hours still takes more.
  The `downloads_shrink` call in DOCS-api.md has the rest.
  The desktop host keeps its files as they came.
- **yt-dlp stays out of every manifest** — fetched at runtime on both
  platforms, so the dependency-freshness gate never sees it (kuhy chose
  bleeding-edge `master` on purpose). Everything else: exact pins, newest stable.

## Tech stack

Flutter 3.50.1 (pin in `.fvmrc`), very_good_analysis, just_audio,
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
- 🚫 never commit cookies.
- 🚫 never break the YouTube blocks. Only tunedeck may pass them.
- 🚫 never take the app off the Pixel or wipe its data.

## Open questions

- The PC app plays YouTube too. Kuhy made this choice on 2027-01-01.
  The file `/etc/hosts` can block YouTube on a PC.
  Only tunedeck may pass that block. The phone app does the same.
  The app must keep that block for all other apps.
  The app must never change that file.
  The PC app shows the Google page to sign in.

## Findings

In [DOCS-spec-findings.md](DOCS-spec-findings.md).

## Deploy time (accepted 2026-11-11)

`scripts/deploy.sh` finishes in about 40 s when the tree is cached and the
inputs are unchanged apart from a versionCode bump, and 70-80 s cold or after
a Dart change. Under 60 s would need R8 code shrinking off or a fixed
versionCode in the shared `phone_deploy.sh`; both were declined. R8 reruns on
every deploy because each one bumps the versionCode in the packaged manifest.
