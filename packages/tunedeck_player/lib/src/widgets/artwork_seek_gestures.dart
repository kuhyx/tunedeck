/// Double-tap and hold-to-scrub seeking on the Now Playing artwork.
library;

import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_player/src/audio_handler.dart' show fastForwardMargin;
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/widgets/scrub_ramp.dart';
import 'package:tunedeck_player/src/widgets/seek_bar.dart';
import 'package:tunedeck_player/src/widgets/seek_bubble.dart';

/// One double-tap moves the playhead this far.
const Duration kDoubleTapStep = Duration(seconds: 5);

/// Double-taps on one side within this window add up into one jump.
const Duration _burstWindow = Duration(milliseconds: 900);

/// Wraps [child]: double-tap a half to jump ±5 s (repeats add up), hold a
/// half to scrub at an accelerating rate and seek once on release.
class ArtworkSeekGestures extends StatefulWidget {
  /// Creates the gesture layer.
  const new({required this.controller, required this.child, super.key});

  /// The player.
  final PlayerController controller;

  /// The artwork.
  final Widget child;

  @override
  State<ArtworkSeekGestures> createState() => _ArtworkSeekGesturesState();
}

class _ArtworkSeekGesturesState extends State<ArtworkSeekGestures>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((e) => _held.value = e);
  final ValueNotifier<Duration> _held = ValueNotifier(Duration.zero);
  Timer? _burstEnd;
  double _tapX = 0;

  /// +1 right / forward, -1 left / back.
  int _side = 1;
  int _taps = 0;

  /// Playhead when the current burst or scrub began. Each step is measured
  /// from it, since the engine's position ticks lag behind a fresh seek.
  Duration _base = Duration.zero;
  bool _scrubbing = false;

  PlayerController get _c => widget.controller;

  /// Track length, or `null` when seeking is off (nothing loaded, live).
  Duration? get _total {
    final d = _c.duration;
    final live = _c.current?.live ?? false;
    return d == null || d <= Duration.zero || live ? null : d;
  }

  int _sideAt(double x) => x < context.size!.width / 2 ? -1 : 1;

  /// Within the track, and never onto its very end: like the handler's own
  /// seeks, a forward jump stops [fastForwardMargin] short so the engine
  /// finishes the item (and the bubble shows where it really lands).
  Duration _clamp(Duration d, Duration total) {
    final last = total > fastForwardMargin
        ? total - fastForwardMargin
        : Duration.zero;
    return d < Duration.zero ? Duration.zero : (d > last ? last : d);
  }

  void _onDoubleTap() {
    final total = _total;
    if (total == null) return;
    final side = _sideAt(_tapX);
    if (_taps == 0 || side != _side) {
      _side = side;
      _taps = 0;
      _base = _c.position.value;
    }
    setState(() => _taps++);
    _burstEnd?.cancel();
    _burstEnd = Timer(_burstWindow, () => setState(() => _taps = 0));
    unawaited(_c.seek(_clamp(_base + kDoubleTapStep * (_side * _taps), total)));
  }

  void _onHoldStart(LongPressStartDetails d) {
    if (_total == null) return;
    _burstEnd?.cancel();
    _held.value = Duration.zero;
    setState(() {
      _taps = 0;
      _side = _sideAt(d.localPosition.dx);
      _base = _c.position.value;
      _scrubbing = true;
    });
    _ticker.start();
  }

  Duration _scrubTarget(Duration total) =>
      _clamp(_base + scrubOffset(_held.value) * _side, total);

  void _onHoldEnd(LongPressEndDetails _) {
    final total = _total;
    if (_scrubbing && total != null) unawaited(_c.seek(_scrubTarget(total)));
    _stopScrub();
  }

  void _stopScrub() {
    _ticker.stop();
    if (_scrubbing && mounted) setState(() => _scrubbing = false);
  }

  @override
  void dispose() {
    _burstEnd?.cancel();
    _ticker.dispose();
    _held.dispose();
    super.dispose();
  }

  IconData get _icon => _side < 0 ? Icons.fast_rewind : Icons.fast_forward;

  Widget _overlay(Widget bubble, {AlignmentGeometry? at}) => Positioned.fill(
    child: IgnorePointer(
      child: Align(alignment: at ?? Alignment.center, child: bubble),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final on = _total != null;
    final jump = (kDoubleTapStep * _taps).inSeconds;
    final sign = _side < 0 ? '−' : '+';
    return Stack(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Shortcuts for a finger; the seek bar does the same for all.
          excludeFromSemantics: true,
          onDoubleTapDown: on ? (d) => _tapX = d.localPosition.dx : null,
          onDoubleTap: on ? _onDoubleTap : null,
          onLongPressStart: on ? _onHoldStart : null,
          onLongPressEnd: on ? _onHoldEnd : null,
          onLongPressCancel: on ? _stopScrub : null,
          child: widget.child,
        ),
        if (_taps > 0)
          _overlay(
            // textgate: signed number only; the icon already says "seek".
            SeekBubble(icon: _icon, label: '$sign$jump'),
            at: _side < 0 ? Alignment.centerLeft : Alignment.centerRight,
          ),
        if (_scrubbing && on)
          _overlay(
            ValueListenableBuilder(
              valueListenable: _held,
              builder: (context, held, _) => SeekBubble(
                icon: _icon,
                label: formatDuration(_scrubTarget(_total!)),
                detail: '${scrubRate(held)}×',
              ),
            ),
          ),
      ],
    );
  }
}
