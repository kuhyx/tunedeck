/// Library: Liked songs entry plus the user's playlists.
library;

import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/liked_songs_screen.dart';
import 'package:tunedeck_library/src/playlist_screen.dart';

/// Lists `backend.libraryPlaylists()`; rows open [PlaylistScreen].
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
    appBar: AppBar(title: const Text('Library')),
    body: AsyncLoader<List<Playlist>>(
      load: backend.libraryPlaylists,
      onLogin: onLogin,
      isEmpty: (_) => false,
      emptyTitle: '',
      emptyMessage: '',
      builder: (ctx, playlists, _, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          children: [
            ListTile(
              leading: const Icon(Icons.favorite),
              title: const Text('Liked songs'),
              onTap: () => _open(
                ctx,
                LikedSongsScreen(
                  backend: backend,
                  onPlayTracks: onPlayTracks,
                  onLogin: onLogin,
                ),
              ),
            ),
            if (playlists.isEmpty)
              const ListTile(title: Text('No playlists yet')),
            for (final p in playlists)
              ListTile(
                leading: const Icon(Icons.queue_music),
                title: Text(p.title),
                subtitle: p.count == null ? null : Text('${p.count} tracks'),
                onTap: () => _open(
                  ctx,
                  PlaylistScreen(
                    backend: backend,
                    playlistId: p.id,
                    title: p.title,
                    onPlayTracks: onPlayTracks,
                    onLogin: onLogin,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
