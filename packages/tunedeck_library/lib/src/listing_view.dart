/// Rows for a [Listing]: playable tracks first, then openable collections.
library;

import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/collection_screen.dart';
import 'package:tunedeck_library/src/track_tile.dart';

/// Builds row `i` of a listing; tapping a track plays all of its tracks.
class ListingRows {
  /// Binds the rows of [listing].
  const new({
    required this.backend,
    required this.listing,
    required this.onPlayTracks,
    this.onLogin,
  });

  /// Backend for row actions and opened pages.
  final Backend backend;

  /// What to show.
  final Listing listing;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Open the login screen.
  final VoidCallback? onLogin;

  /// Number of rows.
  int get length => listing.items.length + listing.collections.length;

  /// Row [i].
  Widget build(int i) {
    final items = listing.items;
    if (i < items.length) {
      final t = items[i];
      return TrackTile(
        key: ValueKey('${t.videoId}#$i'),
        backend: backend,
        track: t,
        onPlay: () => onPlayTracks(items, i),
        onPlayTracks: onPlayTracks,
        onLogin: onLogin,
      );
    }
    final c = listing.collections[i - items.length];
    return CollectionTile(
      key: ValueKey('${c.kind.wire}/${c.browseId}'),
      backend: backend,
      collection: c,
      onPlayTracks: onPlayTracks,
      onLogin: onLogin,
    );
  }
}

/// A scrollable [Listing], with an optional [footer] row (paging state).
class ListingView extends StatelessWidget {
  /// Creates the list.
  const new({required this.rows, this.footer, this.controller, super.key});

  /// The rows.
  final ListingRows rows;

  /// Shown after the last row.
  final Widget? footer;

  /// Scroll controller (paging watches it).
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final footer = this.footer;
    return ListView.builder(
      controller: controller,
      itemCount: rows.length + (footer == null ? 0 : 1),
      itemBuilder: (_, i) => i < rows.length ? rows.build(i) : footer!,
    );
  }
}
