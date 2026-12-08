# `tunedeck` plays YouTube Music and podcasts for kuhy

This app plays YouTube Music and podcasts for kuhy.
It takes the place of Metrolist.
To pull each stream, it always runs the last `master` build of `yt-dlp`.
The UI runs on Flutter, and one Python core does the work.
On Android, Chaquopy hosts that core.
A local wrapper runs the core on the desktop.
`DOCS-spec.md` holds the plan for the app that we chose.
`DOCS-api.md` lays out the API of the core.

## The repo has these parts

- `lib/` holds the app.
- A bar at the foot of the screen holds the main tabs.
- It shows the `Home`, `Search`, `Library`, `Podcasts`, `Downloads`, and `Settings` tabs.
- The `Library` tab shows just the YouTube part.
- The bar has a small player on top of it.
- `lib/host/` holds the link from the app to each host.
- On Android, that link calls a `MethodChannel`.
- On the web, it sends HTTP calls to the desktop wrapper.
- `core/` holds the shared Python core.
- Android packs the core straight from `core/` through the Chaquopy `srcDir`.
- It takes the pins from `core/requirements.txt`, but it leaves out `brotli`.
- `android/app/src/main/python/tunedeck_host.py` just sets up the core.
- The core gets `yt-dlp` at run time, in the back, when the app starts.
- It gets the file from `yt-dlp/yt-dlp-master-builds`.
- It checks the file with `SHA2-256SUMS`.
- Then it loads `yt-dlp` from `files/ytdlp/yt-dlp.zip`.
- `QuickJS-NG` solves the JS checks that YouTube sets.
- `scripts/build_qjs_android.sh` builds it as `jniLibs/<abi>/libqjs.so`.
- The app keeps each download in its own private store.
- The app lists these files and plays them offline.
- Then the app puts one copy of each file in the shared `Music/tunedeck/` folder.
- It does this through MediaStore, on Android 10 and up.
- A phone slot build (`com.kuhy.slotN`) keeps its own `Music/tunedeck-slotN/` folder.
- That build never writes files to the folder of the main build.
- `ExportDir.kt` sets these paths.
- The app locks the cookies from your sign in with `AES-GCM`.
- A key in the Android Keystore guards them (`CookieVault.kt`).
- The core holds them in RAM and in no place else.
- The app copies your state to `/sdcard/tunedeck/backup`.
- The copy holds your feeds, queue and play spots.
- The app copies it on each change.
- It needs the all files switch, which you flip once.
- A new install reads the copy back.
- The app also copies the cookies and the log sign in there.
- It seals them with a key from `ANDROID_ID`.
- A new install also copies your old files back from `Music/tunedeck`.
- Android gives you no way to skip the switch.
- The app has no Firebase copy.

## These commands build and check the app

```bash
flutter build apk --debug
adb -s emulator-5584 install -r build/app/outputs/flutter-apk/app-debug.apk
# it checks that `yt-dlp` has the last `master` build
# it also checks a stream and the core
scripts/check_android_host.sh
# it runs one phase: `launch`, `search`, `play`, `download`, `rss`, or `login`
scripts/check_android_e2e.sh <phase>
# this checks the wrapper and the web build in Xvfb
flutter build web && scripts/check_web_desktop.sh
```

One call of 60 seconds can run each `e2e` phase.
The `all` phase runs each phase in turn.

On the PC of kuhy, you set `chaquopy.buildPython=<path to python3.15>`.
You set it in the `android/local.properties` file.
You need it since the Flutter wrapper hides `~/.local/bin`.
