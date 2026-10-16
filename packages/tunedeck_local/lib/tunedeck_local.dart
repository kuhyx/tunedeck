/// tunedeck's local-side screens: RSS podcasts, downloads and settings.
///
/// Every screen takes a `Backend` through its constructor; playback stays in
/// the app, reached through `onPlayEpisode` / `onPlayLocal` callbacks.
library;

export 'src/add_feed_sheet.dart';
export 'src/common.dart';
export 'src/downloads_controller.dart';
export 'src/downloads_screen.dart';
export 'src/feed_screen.dart';
export 'src/podcasts_screen.dart';
export 'src/settings_screen.dart';
