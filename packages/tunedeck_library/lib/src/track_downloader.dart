/// Optional app hook for library downloads.
library;

import 'package:flutter/widgets.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Starts a download of [track]; completes with the job as started.
typedef StartTrackDownload = Future<DownloadJob> Function(Track track);

/// Routes "Download" from any library screen through the app's own tracker
/// (the root DownloadsController), so the Downloads tab shows its progress.
///
/// Place it above the MaterialApp: action sheets and pushed routes then all
/// see it. Without one, library downloads go straight to the backend.
class TrackDownloader extends InheritedWidget {
  /// Provides [start] to everything below.
  const new({required this.start, required super.child, super.key});

  /// What "Download" calls.
  final StartTrackDownload start;

  /// The nearest hook, if any (no rebuild dependency: read in callbacks).
  static StartTrackDownload? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TrackDownloader>()?.start;

  @override
  bool updateShouldNotify(TrackDownloader oldWidget) =>
      start != oldWidget.start;
}
