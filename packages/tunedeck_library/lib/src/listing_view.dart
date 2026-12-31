/// Rows for a [Listing]: playable tracks first, then openable collections.
library;

import 'package:material_ui/material_ui.dart';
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
  const new({
    required this.rows,
    this.footer,
    this.controller,
    this.anchor,
    this.header,
    super.key,
  }) : assert(header == null || anchor == null, 'an anchored list has no top');

  /// The forward sliver of an anchored list (the scroll view's center).
  static const Key _center = ValueKey('anchor');

  /// The rows.
  final ListingRows rows;

  /// Scrolls above the first row.
  final Widget? header;

  /// Shown after the last row.
  final Widget? footer;

  /// Scroll controller (paging watches it).
  final ScrollController? controller;

  /// When set, the list grows both ways from this row: scroll offset 0 is
  /// its top, and the rows before it stack upward in their own sliver, so
  /// rows inserted above it never move it on screen. Rebasing onto another
  /// row is the caller's job (`ScrollPosition.correctBy`).
  final int? anchor;

  @override
  Widget build(BuildContext context) {
    final footer = this.footer;
    final anchor = this.anchor;
    if (anchor == null) {
      final header = this.header;
      final top = header == null ? 0 : 1;
      return ListView.builder(
        controller: controller,
        itemCount: top + rows.length + (footer == null ? 0 : 1),
        itemBuilder: (_, i) => i < top
            ? header!
            : i - top < rows.length
            ? rows.build(i - top)
            : footer!,
      );
    }
    final split = anchor.clamp(0, rows.length);
    return CustomScrollView(
      controller: controller,
      center: _center,
      slivers: [
        // Grows upward from the anchor: its child 0 is the row just above.
        SliverList.builder(
          itemCount: split,
          itemBuilder: (_, i) => rows.build(split - 1 - i),
        ),
        // The footer is its last (lazy) item: a spinner far below is never
        // built, so it never animates off screen.
        SliverList.builder(
          key: _center,
          itemCount: rows.length - split + (footer == null ? 0 : 1),
          itemBuilder: (_, i) =>
              split + i < rows.length ? rows.build(split + i) : footer!,
        ),
      ],
    );
  }
}
