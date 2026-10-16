/// Liked songs list.
library;

import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/track_tile.dart';

/// Shows `backend.likedSongs()`; every row starts out liked.
class LikedSongsScreen extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Liked songs')),
    body: AsyncLoader<List<Track>>(
      load: backend.likedSongs,
      onLogin: onLogin,
      isEmpty: (t) => t.isEmpty,
      emptyIcon: Icons.favorite_border,
      emptyTitle: 'No liked songs yet',
      emptyMessage: 'Tap the heart on a track to add it here.',
      builder: (_, tracks, _, _) => TrackListView(
        backend: backend,
        tracks: tracks,
        initiallyLiked: true,
        onPlayTracks: onPlayTracks,
        onLogin: onLogin,
      ),
    ),
  );
}
