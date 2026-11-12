/// Library: Liked songs entry plus the user's playlists.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/home_tile.dart';
import 'package:tunedeck_library/src/library_tile.dart';
import 'package:tunedeck_library/src/liked_songs_screen.dart';
import 'package:tunedeck_library/src/playlist_screen.dart';

/// `backend.libraryPlaylists()` as one screen of covers; tiles open
/// [PlaylistScreen].
class LibraryScreen extends StatelessWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.onPlayTracks,
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Open the login screen (shown when logged out).
  final VoidCallback? onLogin;

  void _open(BuildContext context, Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: AsyncLoader<List<Playlist>>(
      load: backend.libraryPlaylists,
      onLogin: onLogin,
      isEmpty: (_) => false,
      emptyLabel: '',
      builder: (ctx, playlists, _, reload) => RefreshIndicator(
        onRefresh: reload,
        child: LayoutBuilder(
          builder: (ctx, box) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: SizedBox(
              height: box.maxHeight,
              child: _grid(ctx, playlists),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _grid(BuildContext context, List<Playlist> playlists) {
    final label = homeLabelHeight(context);
    final tiles = [
      LibraryTile(
        key: const ValueKey('liked'),
        title: '',
        spokenTitle: 'Liked songs',
        icon: Icons.favorite,
        labelHeight: label,
        onOpen: () => _open(
          context,
          LikedSongsScreen(
            backend: backend,
            onPlayTracks: onPlayTracks,
            onLogin: onLogin,
          ),
        ),
      ),
      for (final p in playlists)
        LibraryTile(
          key: ValueKey(p.id),
          title: p.title,
          icon: Icons.queue_music,
          thumbnail: p.thumbnail,
          count: p.count,
          labelHeight: label,
          onOpen: () => _open(
            context,
            PlaylistScreen(
              backend: backend,
              playlistId: p.id,
              title: p.title,
              onPlayTracks: onPlayTracks,
              onLogin: onLogin,
            ),
          ),
        ),
    ];
    return Column(
      children: [
        if (playlists.isEmpty)
          const ListTile(
            leading: Icon(
              Icons.playlist_remove,
              semanticLabel: 'No playlists yet',
            ),
          ),
        Expanded(
          child: FitGrid(
            itemCount: tiles.length,
            labelHeight: label,
            minSquare: 0.8,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              0,
            ),
            itemBuilder: (_, i) => tiles[i],
          ),
        ),
      ],
    );
  }
}
