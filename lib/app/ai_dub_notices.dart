import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// Toasts when a stream starts, or a download finishes, with only an
/// AI-dubbed audio track (the core's `ai_dub`). Event-driven, so a rebuild
/// never repeats one; the player announces once per playback start. Put it
/// in `MaterialApp.builder`, below the ScaffoldMessenger.
class AiDubNotices extends StatefulWidget {
  /// Wraps [child].
  const new({
    required this.player,
    required this.downloads,
    required this.child,
    super.key,
  });

  /// The player (stream starts).
  final PlayerController player;

  /// The downloads controller (finished downloads).
  final DownloadsController downloads;

  /// The app.
  final Widget child;

  @override
  State<AiDubNotices> createState() => _AiDubNoticesState();
}

class _AiDubNoticesState extends State<AiDubNotices> {
  late final List<StreamSubscription<Object?>> _subs;

  @override
  void initState() {
    super.initState();
    _subs = [
      widget.player.aiDubs.listen(
        (item) => _show(
          'Only an AI-dubbed audio track was available for "${item.title}"',
        ),
      ),
      widget.downloads.aiDubs.listen(
        (t) => _show(
          'Downloaded "${t.title}": only an AI-dubbed audio track was '
          'available',
        ),
      ),
    ];
  }

  void _show(String message) {
    if (mounted) showToast(context, message);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The Downloads list's "AI dub" tag for [track], if it needs one.
Widget? aiDubBadgeFor(LocalTrack track) =>
    track.aiDub ? const AiDubBadge() : null;
