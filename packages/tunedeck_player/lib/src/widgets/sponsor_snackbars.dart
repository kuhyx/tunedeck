/// "Skipped `category` · Undo" for every automatic SponsorBlock skip.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/sponsor_skipper.dart';
import 'package:tunedeck_player/src/widgets/segment_marks.dart';

/// Shows a snackbar per skip on the nearest [ScaffoldMessenger]. Put it in
/// `MaterialApp.builder` so it works on every route.
class SponsorSkipSnackbars extends StatefulWidget {
  /// Wraps [child].
  const new({required this.controller, required this.child, super.key});

  /// The player.
  final PlayerController controller;

  /// The app.
  final Widget child;

  @override
  State<SponsorSkipSnackbars> createState() => _SponsorSkipSnackbarsState();
}

class _SponsorSkipSnackbarsState extends State<SponsorSkipSnackbars> {
  late final StreamSubscription<SkipEvent> _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.controller.sponsor.skips.listen(_show);
  }

  void _show(SkipEvent e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          // An action makes SnackBars persist by default; a skip notice
          // must go away on its own.
          persist: false,
          // textgate: fast-forward icon in the category's SponsorBlock
          // colour, and an undo icon button (one-word tooltip); the
          // sentence is spoken-only.
          content: Row(
            children: [
              Icon(
                Icons.fast_forward,
                key: const ValueKey('sponsor-skip-notice'),
                color: segmentColor(e.segment.category),
                semanticLabel: 'Skipped ${e.segment.category.label}',
              ),
              const Spacer(),
              IconButton(
                key: const ValueKey('sponsor-skip-undo'),
                tooltip: 'Undo',
                onPressed: () {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  unawaited(widget.controller.sponsor.undo(e));
                },
                icon: const Icon(Icons.undo, semanticLabel: 'Undo'),
              ),
            ],
          ),
        ),
      );
  }

  @override
  void dispose() {
    unawaited(_sub.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
