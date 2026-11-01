# Fit Library, Podcasts and Downloads on one phone screen
## what
Home is being converted now (`packages/tunedeck_library/lib/src/home_screen.dart` -> `FitGrid` from `~/src/utils/design_system`). Convert the remaining tabs so each fits one phone screen with no vertical scrolling. Search and Settings are exempt (list-shaped).
- Library (`packages/tunedeck_library/lib/src/library_screen.dart`): one `ListView` of `ListTile`s (Liked songs, then one row per playlist with a track-count subtitle).
- Podcasts (`packages/tunedeck_local/lib/src/podcasts_screen.dart`): one `ListView` of `ListTile`s, one per feed (artwork, title, author subtitle), pull-to-refresh.
- Downloads (`packages/tunedeck_local/lib/src/downloads_screen.dart`): a top filter/query bar plus an `Expanded` `ListView` of downloaded files.
## where
The three screen files above; tests under `test/` mirroring `test/app/home_fit_test.dart`.
## must
- No vertical scrolling at Pixel 6a geometry (1080x2400, dpr 2.625, padding top 132 / bottom 63) with the real shell (nav bar + mini-player).
- Dense grid/tiles via `FitGrid`; chips/segments or horizontal paging for overflow.
- Metadata and per-item actions behind long-press or a tap sheet.
- must not: change data, sync or download code.
## done
- One widget test per converted tab like `test/app/home_fit_test.dart`: every vertical Scrollable has `maxScrollExtent == 0`, and at least 9 tiles are hit-testable above the mini-player.
- `flutter test --reporter=compact` exits 0.
## verify
Pixel 6a `23181JEGR08034`, release build: `JAVA_HOME=/usr/lib/jvm/java-21-openjdk ~/.claude/scripts/phone_deploy.sh . --release --stage <step>`. One screenshot per tab via `~/.claude/scripts/phone_vd.sh`.
## read first
- `~/.claude/skills/build-mobile-app/SKILL.md` rule R7.
- `test/app/home_fit_test.dart` and the Home screen as the pattern to copy.
REMOVE ME AFTER FINISH
