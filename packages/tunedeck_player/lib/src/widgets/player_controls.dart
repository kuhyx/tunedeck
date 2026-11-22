/// Transport row (shuffle, previous, play/pause, next, repeat) and like.
library;

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/player_controller.dart';

/// The transport row; every control is a focusable [IconButton].
class PlayerControls extends StatelessWidget {
  /// Creates the row.
  const new({required this.controller, super.key});

  /// The player.
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final repeatOne = c.repeat == AudioServiceRepeatMode.one;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        // textgate: one-word tooltips; the longer words are spoken-only.
        IconButton(
          tooltip: 'Shuffle',
          isSelected: c.shuffle,
          icon: const Icon(Icons.shuffle, semanticLabel: 'Shuffle'),
          onPressed: c.toggleShuffle,
        ),
        IconButton(
          tooltip: 'Previous',
          icon: const Icon(Icons.skip_previous, semanticLabel: 'Previous'),
          onPressed: c.previous,
        ),
        IconButton.filled(
          tooltip: c.playing ? 'Pause' : 'Play',
          iconSize: AppSpacing.xxl,
          icon: Icon(
            c.playing ? Icons.pause : Icons.play_arrow,
            semanticLabel: c.playing ? 'Pause' : 'Play',
          ),
          onPressed: c.togglePlay,
        ),
        IconButton(
          tooltip: 'Next',
          icon: const Icon(Icons.skip_next, semanticLabel: 'Next'),
          onPressed: c.next,
        ),
        IconButton(
          tooltip: 'Repeat',
          isSelected: c.repeat != AudioServiceRepeatMode.none,
          icon: Icon(
            repeatOne ? Icons.repeat_one : Icons.repeat,
            semanticLabel: switch (c.repeat) {
              AudioServiceRepeatMode.none => 'Repeat off',
              AudioServiceRepeatMode.one => 'Repeat one',
              _ => 'Repeat all',
            },
          ),
          onPressed: c.cycleRepeat,
        ),
      ],
    );
  }
}

/// Heart toggle calling `rate_song`; hidden for non-YouTube items.
class LikeButton extends StatelessWidget {
  /// Creates the button.
  const new({required this.controller, super.key});

  /// The player.
  final PlayerController controller;

  Future<void> _toggle(BuildContext context) async {
    try {
      await controller.toggleLike();
    } on BackendException catch (e, s) {
      reportBreak(e, s, where: 'now_playing: like');
      if (context.mounted) {
        showError(context, e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!controller.canLike) return const SizedBox.shrink();
    final liked = controller.liked;
    return IconButton(
      tooltip: liked ? 'Unlike' : 'Like',
      isSelected: liked,
      icon: const Icon(Icons.favorite_border, semanticLabel: 'Like'),
      selectedIcon: const Icon(Icons.favorite, semanticLabel: 'Remove like'),
      onPressed: () => unawaited(_toggle(context)),
    );
  }
}
