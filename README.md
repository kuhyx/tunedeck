# tunedeck

kuhy's own YouTube Music / podcast player (a Metrolist replacement) whose
extraction always runs the newest yt-dlp `master` build. Flutter UI, one
Python core; Android hosts it with Chaquopy, desktop with a local wrapper.
`DOCS-spec.md` holds the agreed spec, `DOCS-api.md` the core API.

## Layout

- `lib/` the app: bottom navigation Home / Search / Library (YouTube only),
  Podcasts, Downloads, Settings, mini player above it. `lib/host/` is the
  platform seam: MethodChannel on Android, HTTP to the desktop wrapper on web.
- `core/` the shared Python core. Android bundles it straight from `core/`
  (Chaquopy `srcDir`, pins from `core/requirements.txt` minus brotli);
  `android/app/src/main/python/tunedeck_host.py` only configures it.
- yt-dlp is downloaded at runtime (app launch, in the background) from
  `yt-dlp/yt-dlp-master-builds` by the core, checked against `SHA2-256SUMS`,
  and imported from `files/ytdlp/yt-dlp.zip`. QuickJS-NG
  (`scripts/build_qjs_android.sh`, `jniLibs/<abi>/libqjs.so`) solves
  YouTube's JS challenges.
- Downloads land app-private (what the app lists and plays, offline) and
  are copied once into shared `Music/tunedeck/` via MediaStore (Android 10+). A phone-slot build (`com.kuhy.slotN`)
  uses its own `Music/tunedeck-slotN/`, never prod's (`ExportDir.kt`).
- Login cookies are kept AES-GCM encrypted under an Android Keystore key
  (`CookieVault.kt`); the core only holds them in memory.

## Run and check

```bash
flutter build apk --debug
adb -s emulator-5584 install -r build/app/outputs/flutter-apk/app-debug.apk
scripts/check_android_host.sh        # yt-dlp == latest master; stream; core
scripts/check_android_e2e.sh <phase> # launch search play download rss login
flutter build web && scripts/check_web_desktop.sh   # wrapper + web, in Xvfb
```

Each e2e phase fits a 60 s action; `all` runs them in sequence.

On kuhy's PC set `chaquopy.buildPython=<path to python3.15>` in
`android/local.properties`: the flutter wrapper hides `~/.local/bin`.
