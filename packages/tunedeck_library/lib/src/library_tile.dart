import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_library/src/home_tile.dart';

/// Cover with a two-line title; tap opens, long-press shows [count].
class LibraryTile extends StatelessWidget {
  /// Creates the tile.
  const new({
    required this.title,
    required this.icon,
    required this.labelHeight,
    required this.onOpen,
    this.thumbnail,
    this.count,
    this.spokenTitle,
    super.key,
  });

  /// Playlist title (user content; empty for built-in tiles).
  final String title;

  /// Screen-reader name when [title] is empty (built-in tiles carry no
  /// painted words, textgate).
  final String? spokenTitle;

  /// Cover glyph when there is no [thumbnail].
  final IconData icon;

  /// Cover image URL.
  final String? thumbnail;

  /// Track count, shown on long-press.
  final int? count;

  /// From [homeLabelHeight].
  final double labelHeight;

  /// Opens the playlist.
  final VoidCallback onOpen;

  Future<void> _details(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    builder: (sheet) => SafeArea(
      child: ListTile(
        title: Text(title),
        subtitle: count == null
            ? null
            : Row(
                spacing: AppSpacing.xs,
                children: [
                  const Icon(
                    Icons.queue_music,
                    size: 16,
                    semanticLabel: 'tracks',
                  ),
                  Text('$count'),
                ],
              ),
        trailing: const Icon(Icons.chevron_right, semanticLabel: 'Open'),
        onTap: () {
          Navigator.of(sheet).pop();
          onOpen();
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    label: spokenTitle ?? title,
    button: true,
    excludeSemantics: true,
    onTap: onOpen,
    onLongPress: () => _details(context),
    child: LayoutBuilder(
      builder: (context, box) {
        final side = math.min(box.maxWidth, box.maxHeight - labelHeight);
        return Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: SizedBox.square(dimension: side, child: _cover()),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: homeTitleStyle(context),
                  ),
                ),
              ],
            ),
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                // one-look: a tap on the cover picture, not a drawn button
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  onTap: onOpen,
                  onLongPress: () => _details(context),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _cover() => Builder(
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      final fallback = ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Center(child: Icon(icon, color: scheme.onSurfaceVariant)),
      );
      final url = thumbnail;
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: url == null
            ? fallback
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      );
    },
  );
}
