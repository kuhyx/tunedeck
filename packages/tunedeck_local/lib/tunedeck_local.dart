/// tunedeck's local-side screens: RSS podcasts, downloads and settings.
///
/// Every screen takes a `Backend` through its constructor; playback stays in
/// the app, reached through `onPlayEpisode` / `onPlayLocal` callbacks.
library;

export 'src/account_section.dart';
export 'src/add_feed_sheet.dart';
export 'src/common.dart';
export 'src/cover_tile.dart';
export 'src/delete_downloads.dart';
export 'src/download_job_tile.dart';
export 'src/download_tile.dart';
export 'src/downloads_audit.dart';
export 'src/downloads_controller.dart';
export 'src/downloads_footer.dart';
export 'src/downloads_jobs.dart';
export 'src/downloads_query.dart';
export 'src/downloads_screen.dart';
export 'src/downloads_toolbar.dart';
export 'src/downloads_view.dart';
export 'src/encoder_tile.dart';
export 'src/feed_screen.dart';
export 'src/feed_tile.dart';
export 'src/icon_confirm.dart';
export 'src/local_library.dart';
export 'src/log_upload_tile.dart';
export 'src/podcasts_screen.dart';
export 'src/query_values.dart';
export 'src/settings_controller.dart';
export 'src/settings_screen.dart';
export 'src/sponsor_settings.dart';
export 'src/ytdlp_section.dart';
