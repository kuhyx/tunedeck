/// Tells the app which track rows the user can see (for stream prefetch).
library;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Called once per row that scrolled (or was built) into view.
typedef TrackShown = void Function(Track track);

/// Provides the [TrackShown] callback to every [ShownTrack] below it. The
/// library does not depend on the player; the app wires one into the other.
class TrackShownScope extends InheritedWidget {
  /// Creates the scope.
  const new({required this.onShown, required super.child, super.key});

  /// Receives each newly visible track.
  final TrackShown onShown;

  /// The callback in scope, if any.
  static TrackShown? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TrackShownScope>()?.onShown;

  @override
  bool updateShouldNotify(TrackShownScope oldWidget) => false;
}

/// Reports [track] to the [TrackShownScope] the first time its row is inside
/// the viewport. A row built off-screen (list cache extent) is reported once
/// the scroll that brings it in has stopped, so a fling asks for nothing.
class ShownTrack extends StatefulWidget {
  /// Wraps [child], the row for [track].
  const new({required this.track, required this.child, super.key});

  /// The track the row shows.
  final Track track;

  /// The row.
  final Widget child;

  @override
  State<ShownTrack> createState() => _ShownTrackState();
}

class _ShownTrackState extends State<ShownTrack> {
  ScrollPosition? _watching;
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (!mounted || _reported) return;
    final report = TrackShownScope.maybeOf(context);
    if (report == null) return;
    final scrolling =
        Scrollable.maybeOf(context)?.position.isScrollingNotifier.value ??
        false;
    if (!scrolling && _onScreen()) {
      _reported = true;
      _unwatch();
      report(widget.track);
    } else {
      _watch();
    }
  }

  bool _onScreen() {
    final box = context.findRenderObject();
    final scrollable = Scrollable.maybeOf(context);
    if (box is! RenderBox || !box.attached || scrollable == null) return true;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return true;
    final position = scrollable.position;
    final start = viewport.getOffsetToReveal(box, 0).offset;
    final length =
        axisDirectionToAxis(scrollable.axisDirection) == Axis.vertical
        ? box.size.height
        : box.size.width;
    return start < position.pixels + position.viewportDimension &&
        start + length > position.pixels;
  }

  void _watch() {
    final position = Scrollable.maybeOf(context)?.position;
    if (position == null || identical(position, _watching)) return;
    _unwatch();
    _watching = position..isScrollingNotifier.addListener(_onScroll);
  }

  void _onScroll() {
    if (_watching?.isScrollingNotifier.value == false) _check();
  }

  void _unwatch() {
    _watching?.isScrollingNotifier.removeListener(_onScroll);
    _watching = null;
  }

  @override
  void dispose() {
    _unwatch();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
