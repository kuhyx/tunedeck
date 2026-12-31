/// Square cover art with a placeholder for missing / failing images.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_covers/tunedeck_covers.dart';
import 'package:tunedeck_player/src/queue_item.dart';

/// Rounded cover art of a queue item, also offline when it is downloaded;
/// falls back to a music-note tile.
class Artwork extends StatelessWidget {
  /// Shows the cover of [item] at [size] (or filling the parent when `null`).
  const new({required this.item, this.size, super.key});

  /// Whose cover.
  final QueueItem? item;

  /// Edge length.
  final double? size;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final item = this.item;
    return AppPhoto(
      child: SizedBox.square(
        dimension: size,
        // The download index may load after the first frame.
        child: ListenableBuilder(
          listenable: localCovers,
          builder: (_, _) => CoverImage(
            url: item?.artwork,
            path: item?.coverPath,
            webOnTop: item is! LocalItem,
            fallback: ColoredBox(
              color: scheme.surfaceContainerHighest,
              child: Center(
                child: Icon(Icons.music_note, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
