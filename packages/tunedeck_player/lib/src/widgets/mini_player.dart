/// The collapsed player bar shown above the app's navigation.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/widgets/artwork.dart';
import 'package:tunedeck_player/src/widgets/now_playing_screen.dart';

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
            InkWell(
              onTap: () => _open(context),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(
                  children: [
                    Artwork(url: item.artwork, size: AppSpacing.xxl),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                    IconButton(
                      tooltip: controller.playing ? 'Pause' : 'Play',
                      icon: Icon(
                        controller.playing ? Icons.pause : Icons.play_arrow,
                      ),
                      onPressed: controller.togglePlay,
                    ),
                    IconButton(
                      tooltip: 'Next',
                      icon: const Icon(Icons.skip_next),
                      onPressed: controller.next,
                    ),
                  ],
                ),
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
        minHeight: 2,
        value: total == 0 ? 0 : (pos.inMilliseconds / total).clamp(0, 1),
      );
    },
  );
}
