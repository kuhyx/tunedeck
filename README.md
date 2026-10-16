# tunedeck

kuhy's own YouTube Music / podcast player (a Metrolist replacement) whose
extraction always runs the newest yt-dlp `master` build. Flutter UI, one
Python core; Android hosts it with Chaquopy, desktop with a local wrapper.
`DOCS-spec.md` holds the agreed spec, `DOCS-api.md` the core API.

## Android host (phase 1)

- `android/app/src/main/python/tunedeck_host.py` answers the `tunedeck/core`
  MethodChannel: `ytdlp_version`, `ytdlp_update`, `extract_audio`.
- yt-dlp is downloaded at runtime (app launch, in the background, and on
  demand) from `yt-dlp/yt-dlp-master-builds`, checked against
  `SHA2-256SUMS`, and imported from a versioned zipapp in filesDir.
- yt-dlp solves YouTube's JS challenges with QuickJS-NG, built statically
  against Bionic by `scripts/build_qjs_android.sh` and shipped as
  `jniLibs/<abi>/libqjs.so` (x86_64 + arm64-v8a).

## Run and check

```bash
flutter build apk --debug
adb -s emulator-5584 install -r build/app/outputs/flutter-apk/app-debug.apk
scripts/check_android_host.sh        # yt-dlp == latest master; stream fetches
```

On kuhy's PC set `chaquopy.buildPython=<path to python3.15>` in
`android/local.properties`: the flutter wrapper hides `~/.local/bin`.
