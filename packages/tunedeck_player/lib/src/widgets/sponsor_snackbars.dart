/// "Skipped `category` · Undo" for every automatic SponsorBlock skip.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/sponsor_skipper.dart';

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
          content: Text('Skipped ${e.segment.category.label}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => unawaited(widget.controller.sponsor.undo(e)),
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
