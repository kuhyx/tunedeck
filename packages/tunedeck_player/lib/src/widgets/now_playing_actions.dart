/// Now-playing app-bar actions (start radio, save queue) and the radio
/// badge. The app supplies the work: the player package knows no library.
library;

import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/queue_item.dart';

/// Starts a radio from [track]; [context] is the now-playing screen.
typedef StartRadioFrom = void Function(BuildContext context, Track track);

/// Saves the queue as a playlist; [context] is the now-playing screen.
typedef SaveQueue = void Function(BuildContext context);

/// "Start radio" (the playing item is a YouTube track) and "Save queue as
/// playlist" (anything queued); each only with its callback.
class NowPlayingActions extends StatelessWidget {
  /// Creates the actions.
  const new({
    required this.controller,
    this.onStartRadio,
    this.onSaveQueue,
    super.key,
  });

  /// The player.
  final PlayerController controller;

  /// "Start radio"; `null` hides it.
  final StartRadioFrom? onStartRadio;

  /// "Save queue as playlist"; `null` hides it.
  final SaveQueue? onSaveQueue;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final radio = onStartRadio;
      final save = onSaveQueue;
      final current = controller.current;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (radio != null && current is YoutubeItem)
            IconButton(
              tooltip: 'Start radio',
              icon: const Icon(Icons.radio),
              onPressed: () => radio(context, current.track),
            ),
          if (save != null && controller.items.isNotEmpty)
            IconButton(
              tooltip: 'Save queue as playlist',
              icon: const Icon(Icons.playlist_add),
              onPressed: () => save(context),
            ),
        ],
      );
    },
  );
}

/// "Radio" chip for the queue header while an auto-extending queue runs.
class RadioBadge extends StatelessWidget {
  /// Creates the badge.
  const new({super.key});

  @override
  Widget build(BuildContext context) => const Chip(
    key: ValueKey('now-playing-radio'),
    avatar: Icon(Icons.radio, size: 18),
    label: Text('Radio'),
    visualDensity: VisualDensity.compact,
  );
}
