/// One square cover tile of the Home grid.
library;

import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/shown_track.dart';
import 'package:tunedeck_library/src/track_tile.dart';

/// Height a [HomeTile] reserves under its cover: two lines of title in the
/// current text scale, plus the gap above them.
double homeLabelHeight(BuildContext context) {
  // One line box of the title style, doubled: no sample glyphs needed.
  final painter = TextPainter(
    text: TextSpan(style: homeTitleStyle(context)),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  );
  final height = painter.preferredLineHeight * 2;
  painter.dispose();
  return height + AppSpacing.xs;
}

/// The style of a [HomeTile]'s title.
TextStyle? homeTitleStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyLarge;

/// Square cover with a two-line title under it; fills its [FitGrid] cell.
class HomeTile extends StatelessWidget {
  /// Creates a tile; tap calls [onPlay], long-press calls [onActions].
  const new({
    required this.track,
    required this.onPlay,
    required this.onActions,
    required this.labelHeight,
    super.key,
  });

  /// The track shown.
  final Track track;

  /// Play the track (its whole section).
  final VoidCallback onPlay;

  /// Open the action sheet.
  final VoidCallback onActions;

  /// Space under the cover, from [homeLabelHeight].
  final double labelHeight;

  @override
  Widget build(BuildContext context) => ShownTrack(
    track: track,
    child: Semantics(
      label: track.title,
      button: true,
      excludeSemantics: true,
      onTap: onPlay,
      onLongPress: onActions,
      child: LayoutBuilder(
        builder: (context, box) {
          final cover = math.min(box.maxWidth, box.maxHeight - labelHeight);
          return Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: cover,
              height: box.maxHeight,
              child: Stack(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox.square(
                        dimension: cover,
                        child: _Cover(track.thumbnail),
                      ),
                      Expanded(child: _label(context)),
                    ],
                  ),
                  Positioned.fill(
                    child: Material(
                      type: MaterialType.transparency,
                      // one-look: a tap on the cover picture, not a drawn button
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        onTap: onPlay,
                        onLongPress: onActions,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _label(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (track.live) const LiveBadge(),
        Flexible(
          child: Text(
            track.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: homeTitleStyle(context),
          ),
        ),
      ],
    ),
  );
}

/// A [HomeTile] for a mix, playlist, album or artist: tap opens it.
class HomeCollectionTile extends StatelessWidget {
  /// Creates a tile; tap calls [onOpen].
  const new({
    required this.collection,
    required this.onOpen,
    required this.labelHeight,
    super.key,
  });

  /// The collection shown.
  final Collection collection;

  /// Open the collection.
  final VoidCallback onOpen;

  /// Space under the cover, from [homeLabelHeight].
  final double labelHeight;

  @override
  Widget build(BuildContext context) => Semantics(
    label: collection.title,
    button: true,
    excludeSemantics: true,
    onTap: onOpen,
    child: LayoutBuilder(
      builder: (context, box) {
        final cover = math.min(box.maxWidth, box.maxHeight - labelHeight);
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: cover,
            // one-look: a tap on the cover picture, not a drawn button
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              onTap: onOpen,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox.square(
                    dimension: cover,
                    child: _Cover(collection.thumbnail),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      collection.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: homeTitleStyle(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _Cover extends StatelessWidget {
  const new(this.url);

  final String? url;

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Center(child: Icon(Icons.music_note)),
    );
    final u = url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: u == null
          ? fallback
          : Image.network(
              u,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}
