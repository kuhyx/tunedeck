# CLAUDE.md — tunedeck

Flutter app (3.50.1, pinned in `.fvmrc`; Android + web) replacing Metrolist:
YouTube Music + audio-only YouTube + RSS podcasts, extraction always on the
newest yt-dlp `master` build. Remote: `github.com/kuhyx/tunedeck` (public).
`DOCS-spec.md` is the agreed spec, `DOCS-api.md` the core API contract.

- `lib/` Flutter app, tests mirror it under `test/`.
- `android/app/src/main/python/` the Chaquopy host (`tunedeck_host.py`,
  configuration only); `core/` is the shared Python core, bundled into the
  APK from `core/` itself; `packages/` Flutter feature packages.
- Debug builds carry a self-test bridge (`SelfTestReceiver` -> core or the
  Dart `SelfTestChannel`), driven by the `scripts/check_android_*.sh` scripts.
- yt-dlp is never in a manifest: the host downloads the master zipapp from
  `yt-dlp/yt-dlp-master-builds` at runtime into filesDir.
- Device checks run on the Pixel 6a `23181JEGR08034` (the SDK emulator is
  gone): release build, deployed staged with `JAVA_HOME=/usr/lib/jvm/java-21-openjdk
  ~/.claude/scripts/phone_deploy.sh . --release --stage <step>`, driven via
  `~/.claude/scripts/phone_vd.sh`. Never uninstall.
- Every Gradle/Flutter build goes through `~/.claude/scripts/capped.sh`
  (`CAP_MEM=4G CAP_CPU_PCT=20`) and must fit the 60 s action cap.

## Commands

- run: `flutter run -d 23181JEGR08034`
- test: `flutter test --reporter=compact`
- nightly: `fvm dart format --output=none --set-exit-if-changed lib test && fvm flutter test --reporter=compact -j 4`
- test-changed: `scripts/test_changed.sh`
- lint: n/a: dropped (kuhy, 2026-11-27)
- coverage: `flutter test --coverage --reporter=compact`
- coverage-gaps: `coverage-gaps coverage/lcov.info`
- build: `flutter build apk --debug`
- device-check: `scripts/check_android_host.sh` (core bridge) and
  `scripts/check_android_e2e.sh <phase>` (UI flows, debug APK)
- latency: `scripts/latency_report.sh [-s serial]` (count/p50/p90 per source from
  the app's `latency.jsonl`; exit 1 when a target is missed) after
  `scripts/check_latency.sh cold|prefetched|download|local <ids>` drives plays
- kotlin-check: `scripts/check_export_dir.sh` (JVM tests: the slot-safe export dir, the shrinker's resampler + MP4 writer)
- web-check: `flutter build web && scripts/check_web_desktop.sh` (Xvfb only)
- deploy: `git -C ~/src/tunedeck pull --ff-only && ~/src/tunedeck/scripts/deploy.sh`
  (puts a release build on the app store; the phone takes it from there.
  `--stage health` checks the app on the phone. Offline tests: `scripts/check_deploy.sh`)
