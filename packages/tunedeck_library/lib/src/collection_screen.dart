/// Non-song search hits (albums, artists, playlists, podcasts) and their page.
library;

import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/track_tile.dart';

IconData _iconFor(CollectionKind kind) => switch (kind) {
  CollectionKind.album => Icons.album,
  CollectionKind.artist => Icons.person,
  CollectionKind.playlist => Icons.queue_music,
  CollectionKind.podcast => Icons.podcasts,
};

/// A search-result row for a [Collection]; tapping opens [CollectionScreen].
class CollectionTile extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.backend,
    required this.collection,
    required this.onPlayTracks,
    this.onLogin,
    super.key,
  });

  /// Data source for the opened page.
  final Backend backend;

  /// The hit shown.
  final Collection collection;

  /// Start playback from the opened page.
  final PlayTracks onPlayTracks;

  /// Open the login screen.
  final VoidCallback? onLogin;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: TrackThumb(collection.thumbnail),
    title: Text(collection.title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: collection.subtitle == null
        ? null
        : Text(
            collection.subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
    trailing: Icon(_iconFor(collection.kind)),
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CollectionScreen(
          backend: backend,
          collection: collection,
          onPlayTracks: onPlayTracks,
          onLogin: onLogin,
        ),
      ),
    ),
  );
}

/// Shows `backend.browse(...)` for [collection] with the usual track actions.
class CollectionScreen extends StatelessWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.collection,
    required this.onPlayTracks,
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// What to open.
  final Collection collection;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Open the login screen (shown when logged out).
  final VoidCallback? onLogin;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(collection.title)),
    body: AsyncLoader<(String, List<Track>)>(
      load: () => backend.browse(collection.browseId, collection.kind),
      onLogin: onLogin,
      isEmpty: (d) => d.$2.isEmpty,
      emptyIcon: _iconFor(collection.kind),
      emptyTitle: 'Nothing to play here',
      emptyMessage: 'This ${collection.kind.name} has no tracks.',
      builder: (_, data, _, _) => TrackListView(
        backend: backend,
        tracks: data.$2,
        onPlayTracks: onPlayTracks,
        onLogin: onLogin,
      ),
    ),
  );
}
