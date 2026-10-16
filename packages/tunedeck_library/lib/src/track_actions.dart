/// The per-track action sheet: play, add to playlist, remove, download.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/add_to_playlist.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/src/track_downloader.dart';

/// Starts a download for [track] and reports the outcome in a snackbar.
///
/// Goes through the app's [TrackDownloader] when there is one.
Future<void> downloadWithFeedback(
  BuildContext context,
  Backend backend,
  Track track,
) async {
  final start = TrackDownloader.maybeOf(context);
  try {
    final job = await (start != null
        ? start(track)
        : backend.downloadTrack(track.videoId));
    if (!context.mounted) {
      return;
    }
    if (job.state == JobState.failed) {
      showError(context, job.error ?? 'Download failed: ${track.title}');
    } else {
      showToast(context, 'Downloading "${track.title}"');
    }
  } on BackendException catch (e) {
    if (context.mounted) {
      showError(context, errorText(e));
    }
  }
}

/// Opens the action sheet for [track].
///
/// [onRemove] is offered only inside a playlist; the caller performs the
/// actual removal.
Future<void> showTrackActions(
  BuildContext context, {
  required Backend backend,
  required Track track,
  required VoidCallback onPlay,
  VoidCallback? onRemove,
  VoidCallback? onLogin,
}) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (sheet) {
      void run(VoidCallback action) {
        Navigator.of(sheet).pop();
        action();
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(track.title, maxLines: 1),
              subtitle: Text(trackSubtitle(track), maxLines: 1),
            ),
            ListTile(
              leading: const Icon(Icons.play_arrow),
              title: const Text('Play'),
              onTap: () => run(onPlay),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: const Text('Add to playlist'),
              onTap: () => run(
                () => showAddToPlaylist(
                  context,
                  backend: backend,
                  track: track,
                  onLogin: onLogin,
                ),
              ),
            ),
            if (onRemove != null)
              ListTile(
                leading: const Icon(Icons.remove_circle_outline),
                title: const Text('Remove from playlist'),
                onTap: () => run(onRemove),
              ),
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Download'),
              onTap: () =>
                  run(() => downloadWithFeedback(context, backend, track)),
            ),
          ],
        ),
      );
    },
  );
}
