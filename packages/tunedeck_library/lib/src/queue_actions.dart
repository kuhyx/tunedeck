/// The app's queue hooks for the track sheet: play next, add, radio.
library;

import 'package:flutter/widgets.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Queues [track] (the app wraps it for the player).
typedef QueueTrack = Future<void> Function(Track track);

/// Starts a radio from [track]; [context] is the screen that asked, still
/// mounted, for the app's error snackbar.
typedef StartTrackRadio = Future<void> Function(
  BuildContext context,
  Track track,
);

/// Gives every track sheet "Play next", "Add to queue" and "Start radio".
///
/// Like [TrackDownloader], place it above the MaterialApp so the sheets of
/// pushed routes see it too; without one the sheet offers none of them.
class QueueActions extends InheritedWidget {
  /// Provides the hooks to everything below.
  const new({
    required this.playNext,
    required this.addToQueue,
    required super.child,
    this.startRadio,
    super.key,
  });

  /// "Play next": right after the playing item.
  final QueueTrack playNext;

  /// "Add to queue": at the end.
  final QueueTrack addToQueue;

  /// "Start radio"; `null` hides it (no YouTube Music radio on this host).
  final StartTrackRadio? startRadio;

  /// The nearest hooks, if any (no rebuild dependency: read in callbacks).
  static QueueActions? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<QueueActions>();

  @override
  bool updateShouldNotify(QueueActions oldWidget) =>
      playNext != oldWidget.playNext ||
      addToQueue != oldWidget.addToQueue ||
      startRadio != oldWidget.startRadio;
}
