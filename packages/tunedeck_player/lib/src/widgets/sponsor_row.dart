/// SponsorBlock labels (whole-video, chapter) and "Jump to highlight".
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_player/src/player_controller.dart';

/// Under the seek bar on Now Playing; empty when there is nothing to show.
class SponsorRow extends StatelessWidget {
  /// Creates the row.
  const new({required this.controller, super.key});

  /// The player.
  final PlayerController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller.sponsor, controller.position]),
    builder: (context, _) {
      final sponsor = controller.sponsor;
      final labels = sponsor.labelsAt(controller.position.value);
      final highlight = sponsor.highlight;
      if (labels.isEmpty && highlight == null) return const SizedBox.shrink();
      return Wrap(
        spacing: AppSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final l in labels) Chip(label: Text(l)),
          if (highlight != null)
            TextButton.icon(
              onPressed: () => unawaited(sponsor.jumpToHighlight()),
              icon: const Icon(Icons.star_outline),
              label: const Text('Jump to highlight'),
            ),
        ],
      );
    },
  );
}
