/// The collapsed player bar shown above the app's navigation.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/widgets/ai_dub_badge.dart';
import 'package:tunedeck_player/src/widgets/artwork.dart';
import 'package:tunedeck_player/src/widgets/now_playing_screen.dart';

/// Spoken-only label (textgate): screen readers and device checks read it,
/// nothing paints it.
const _openSemanticLabel = 'Open now playing';

/// Artwork, title, play/pause and next; activating it opens now-playing.
///
/// Renders nothing while the queue is empty.
class MiniPlayer extends StatelessWidget {
  /// Creates the bar; [onOpen] overrides the default route push.
  const new({required this.controller, this.onOpen, super.key});

  /// The player.
  final PlayerController controller;

  /// Called instead of pushing [NowPlayingScreen].
  final VoidCallback? onOpen;

  void _open(BuildContext context) {
    final onOpen = this.onOpen;
    if (onOpen != null) return onOpen();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NowPlayingScreen(controller: controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final item = controller.current;
      if (item == null) return const SizedBox.shrink();
      final theme = Theme.of(context);
      return Material(
        color: theme.colorScheme.surfaceContainerHighest,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Progress(controller: controller),
            ListTile(
              key: const ValueKey('mini-player'),
              onTap: () => _open(context),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
              ),
              // A player bar, not a list row: the home grid above fits to its
              // height, and 56 px adds a row there that cuts two-line titles.
              // one-look: player bar height the home grid is fitted to
              minTileHeight: AppSpacing.xxl + 2 * AppSpacing.sm,
              leading: Artwork(url: item.artwork, size: AppSpacing.xxl),
              // A stable handle for device checks: the title text changes
              // (row title -> resolved original title).
              title: Semantics(
                label: _openSemanticLabel,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BadgedTitle(
                      item.title,
                      aiDub: controller.isAiDub(item),
                      style: theme.textTheme.bodyLarge,
                    ),
                    Text(
                      item.artists.join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: controller.playing ? 'Pause' : 'Play',
                    icon: Icon(
                      controller.playing ? Icons.pause : Icons.play_arrow,
                      semanticLabel: controller.playing ? 'Pause' : 'Play',
                    ),
                    onPressed: controller.togglePlay,
                  ),
                  IconButton(
                    tooltip: 'Next',
                    icon: const Icon(Icons.skip_next, semanticLabel: 'Next'),
                    onPressed: controller.next,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Progress extends StatelessWidget {
  const new({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Duration>(
    valueListenable: controller.position,
    builder: (context, pos, _) {
      final total = controller.duration?.inMilliseconds ?? 0;
      return LinearProgressIndicator(
        value: total == 0 ? 0 : (pos.inMilliseconds / total).clamp(0, 1),
      );
    },
  );
}
