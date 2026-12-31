/// One playlist and its tracks, with remove-from-playlist.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/src/page_heading.dart';
import 'package:tunedeck_library/src/track_tile.dart';

/// Shows `backend.playlist(id)`; [title] is used until the header loads.
class PlaylistScreen extends StatelessWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.playlistId,
    required this.onPlayTracks,
    this.title = 'Playlist',
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// Playlist to show.
  final String playlistId;

  /// App-bar title before the header loads.
  final String title;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Open the login screen (shown when logged out).
  final VoidCallback? onLogin;

  Future<void> _remove(
    BuildContext context,
    (Playlist, List<Track>) data,
    Track track,
    void Function((Playlist, List<Track>)) update,
  ) async {
    try {
      await backend.removePlaylistItems(playlistId, [track.videoId]);
      update((
        data.$1,
        [
          for (final t in data.$2)
            if (t.videoId != track.videoId) t,
        ],
      ));
      if (context.mounted) {
        showToast(context, 'Removed "${track.title}"');
      }
    } on BackendException catch (e, s) {
      reportBreak(e, s, where: 'playlist: remove');
      if (context.mounted) {
        showError(context, errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) => AppPage(
    name: title,
    body: AsyncLoader<(Playlist, List<Track>)>(
      load: () => backend.playlist(playlistId),
      onLogin: onLogin,
      isEmpty: (d) => d.$2.isEmpty,
      emptyIcon: Icons.queue_music,
      emptySemantics: 'This playlist is empty',
      builder: (ctx, data, update, _) => TrackListView(
        header: PageHeading(title),
        backend: backend,
        tracks: data.$2,
        onPlayTracks: onPlayTracks,
        onLogin: onLogin,
        onRemove: (t) => _remove(ctx, data, t, update),
      ),
    ),
  );
}
