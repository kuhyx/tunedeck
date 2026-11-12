/// The queue as a reorderable sliver list, in play order (what plays next);
/// the current item is highlighted.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/widgets/ai_dub_badge.dart';
import 'package:tunedeck_player/src/widgets/artwork.dart';

/// One focusable [ListTile] per queue entry, keyed by its entry id:
/// activating it jumps there, the drag handle reorders, a swipe removes.
class QueueSliver extends StatelessWidget {
  /// Creates the list.
  const new({required this.controller, super.key});

  /// The player.
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final entries = controller.entries;
    final scheme = Theme.of(context).colorScheme;
    return SliverReorderableList(
      itemCount: entries.length,
      // onReorderItem already gives the final position moveItem takes.
      onReorderItem: controller.moveItem,
      proxyDecorator: (child, _, _) =>
          Material(color: scheme.surfaceContainerHigh, child: child),
      itemBuilder: (context, row) {
        final entry = entries[row];
        final item = entry.item;
        final isCurrent = entry.index == controller.index;
        return Dismissible(
          key: ValueKey(entry.id),
          direction: DismissDirection.endToStart,
          background: ColoredBox(
            color: scheme.errorContainer,
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Icon(Icons.delete, color: scheme.onErrorContainer),
              ),
            ),
          ),
          onDismissed: (_) => controller.removeAt(row),
          child: ListTile(
            selected: isCurrent,
            selectedColor: scheme.primary,
            leading: Artwork(url: item.artwork, size: AppSpacing.xxl),
            title: BadgedTitle(item.title, aiDub: controller.isAiDub(item)),
            subtitle: Text(
              item.artists.join(', '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isCurrent) const Icon(Icons.graphic_eq),
                ReorderableDragStartListener(
                  index: row,
                  child: const Padding(
                    padding: EdgeInsets.all(AppSpacing.sm),
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ],
            ),
            onTap: () => controller.jumpTo(entry.index),
          ),
        );
      },
    );
  }
}
