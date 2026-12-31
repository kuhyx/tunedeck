/// Non-song hits (albums, artists, playlists, podcasts, channels) and the
/// browse page behind the browsable ones.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/artist_links.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/page_heading.dart';
import 'package:tunedeck_library/src/track_tile.dart';

IconData _iconFor(CollectionKind kind) => switch (kind) {
  CollectionKind.album => Icons.album,
  CollectionKind.artist => Icons.person,
  CollectionKind.playlist => Icons.queue_music,
  CollectionKind.podcast => Icons.podcasts,
  CollectionKind.channel => Icons.subscriptions,
  CollectionKind.ytPlaylist => Icons.playlist_play,
};

/// A row for a [Collection]: artists open their artist page, channels their
/// channel page, everything else [CollectionScreen].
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
    onTap: () => openCollection(
      context,
      backend: backend,
      collection: collection,
      onPlayTracks: onPlayTracks,
      onLogin: onLogin,
    ),
  );
}

/// Opens [collection]: artists their artist page, channels their channel
/// page, everything else [CollectionScreen].
void openCollection(
  BuildContext context, {
  required Backend backend,
  required Collection collection,
  required PlayTracks onPlayTracks,
  VoidCallback? onLogin,
}) => switch (collection.kind) {
  CollectionKind.artist => openArtist(
    context,
    backend: backend,
    artistId: collection.browseId,
    name: collection.title,
    onPlayTracks: onPlayTracks,
    onLogin: onLogin,
  ),
  CollectionKind.channel => openChannel(
    context,
    backend: backend,
    channelId: collection.browseId,
    title: collection.title,
    onPlayTracks: onPlayTracks,
    onLogin: onLogin,
  ),
  _ => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => CollectionScreen(
        backend: backend,
        collection: collection,
        onPlayTracks: onPlayTracks,
        onLogin: onLogin,
      ),
    ),
  ),
};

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
  Widget build(BuildContext context) => AppPage(
    name: collection.title,
    body: AsyncLoader<(String, List<Track>)>(
      load: () => backend.browse(collection.browseId, collection.kind),
      onLogin: onLogin,
      isEmpty: (d) => d.$2.isEmpty,
      emptyIcon: _iconFor(collection.kind),
      emptySemantics: 'Nothing to play here',
      builder: (_, data, _, _) => TrackListView(
        header: PageHeading(collection.title),
        backend: backend,
        tracks: data.$2,
        onPlayTracks: onPlayTracks,
        onLogin: onLogin,
      ),
    ),
  );
}
