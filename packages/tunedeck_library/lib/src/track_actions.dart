/// The per-track action sheet: play, play next, add to queue, start radio,
/// add to playlist, remove, download, go to artist / channel.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/add_to_playlist.dart';
import 'package:tunedeck_library/src/artist_links.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/src/like_button.dart';
import 'package:tunedeck_library/src/queue_actions.dart';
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
  } on BackendException catch (e, s) {
    reportBreak(e, s, where: 'track_actions: download');
    if (context.mounted) {
      showError(context, errorText(e));
    }
  }
}

/// Opens the action sheet for [track].
///
/// [onRemove] is offered only inside a playlist; the caller performs the
/// actual removal. "Go to artist" / "Go to channel" need [onPlayTracks]
/// (playback from the opened page) and a link on the track. The queue
/// entries come from the app's [QueueActions], when there is one. A tile with
/// no heart of its own sets [showLike] to put one in the header.
Future<void> showTrackActions(
  BuildContext context, {
  required Backend backend,
  required Track track,
  required VoidCallback onPlay,
  VoidCallback? onRemove,
  VoidCallback? onLogin,
  PlayTracks? onPlayTracks,
  bool showLike = false,
}) {
  final channel = track.channelId;
  final queue = QueueActions.maybeOf(context);
  final radio = queue?.startRadio;
  return showModalBottomSheet<void>(
    context: context,
    builder: (sheet) {
      void run(VoidCallback action) {
        Navigator.of(sheet).pop();
        action();
      }

      // Up to ten entries: scroll rather than overflow a short screen.
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(track.title, maxLines: 1),
                subtitle: Text(trackSubtitle(track), maxLines: 1),
                trailing: showLike
                    ? LikeButton(backend: backend, track: track)
                    : null,
              ),
              ListTile(
                leading: const Icon(Icons.play_arrow, semanticLabel: 'Play'),
                onTap: () => run(onPlay),
              ),
              if (queue != null) ...[
                ListTile(
                  leading: const Icon(
                    Icons.playlist_play,
                    semanticLabel: 'Play next',
                  ),
                  onTap: () => run(() {
                    unawaited(queue.playNext(track));
                    showToast(context, 'Playing "${track.title}" next');
                  }),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.add_to_queue,
                    semanticLabel: 'Add to queue',
                  ),
                  onTap: () => run(() {
                    unawaited(queue.addToQueue(track));
                    showToast(context, 'Added "${track.title}" to the queue');
                  }),
                ),
              ],
              if (radio != null)
                ListTile(
                  leading: const Icon(
                    Icons.radio,
                    semanticLabel: 'Start radio',
                  ),
                  onTap: () => run(() => radio(context, track)),
                ),
              ListTile(
                leading: const Icon(
                  Icons.playlist_add,
                  semanticLabel: 'Add to playlist',
                ),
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
                  leading: const Icon(
                    Icons.remove_circle_outline,
                    semanticLabel: 'Remove from playlist',
                  ),
                  onTap: () => run(onRemove),
                ),
              ListTile(
                leading: const Icon(Icons.download, semanticLabel: 'Download'),
                onTap: () =>
                    run(() => downloadWithFeedback(context, backend, track)),
              ),
              if (onPlayTracks != null && track.artistLinks.isNotEmpty)
                ListTile(
                  leading: const Icon(
                    Icons.person,
                    semanticLabel: 'Go to artist',
                  ),
                  onTap: () => run(
                    () => goToArtist(
                      context,
                      backend: backend,
                      track: track,
                      onPlayTracks: onPlayTracks,
                      onLogin: onLogin,
                    ),
                  ),
                ),
              if (onPlayTracks != null && channel != null)
                ListTile(
                  leading: const Icon(
                    Icons.subscriptions,
                    semanticLabel: 'Go to channel',
                  ),
                  onTap: () => run(
                    () => openChannel(
                      context,
                      backend: backend,
                      channelId: channel,
                      onPlayTracks: onPlayTracks,
                      onLogin: onLogin,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
