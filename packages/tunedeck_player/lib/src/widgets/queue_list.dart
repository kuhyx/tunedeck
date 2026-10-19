/// The queue as a sliver list; the current item is highlighted.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/widgets/ai_dub_badge.dart';
import 'package:tunedeck_player/src/widgets/artwork.dart';

/// One focusable [ListTile] per queue entry; activating it jumps there.
class QueueSliver extends StatelessWidget {
  /// Creates the list.
  const new({required this.controller, super.key});

  /// The player.
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final items = controller.items;
    final scheme = Theme.of(context).colorScheme;
    return SliverList.builder(
      itemCount: items.length,
      itemBuilder: (context, i) {
        final item = items[i];
        final isCurrent = i == controller.index;
        return ListTile(
          key: ValueKey('queue-$i'),
          selected: isCurrent,
          selectedColor: scheme.primary,
          leading: Artwork(url: item.artwork, size: AppSpacing.xxl),
          title: BadgedTitle(item.title, aiDub: controller.isAiDub(item)),
          subtitle: Text(
            item.artists.join(', '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: isCurrent ? const Icon(Icons.graphic_eq) : null,
          onTap: () => controller.jumpTo(i),
        );
      },
    );
  }
}
