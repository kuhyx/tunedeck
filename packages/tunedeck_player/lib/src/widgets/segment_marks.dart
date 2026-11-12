/// Coloured SponsorBlock marks painted into the seek bar's track.
library;

import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// SponsorBlock's own category colours (what users of the browser
/// extension recognise); chapters are labels, not marks.
Color? segmentColor(SponsorCategory c) => switch (c) {
  SponsorCategory.sponsor => const Color(0xFF00D400),
  SponsorCategory.selfpromo => const Color(0xFFFFFF00),
  SponsorCategory.interaction => const Color(0xFFCC00FF),
  SponsorCategory.intro => const Color(0xFF00FFFF),
  SponsorCategory.outro => const Color(0xFF0202ED),
  SponsorCategory.preview => const Color(0xFF008FD6),
  SponsorCategory.filler => const Color(0xFF7300FF),
  SponsorCategory.musicOfftopic => const Color(0xFFFF9900),
  SponsorCategory.exclusiveAccess => const Color(0xFF008A5C),
  SponsorCategory.poiHighlight => const Color(0xFFFF1684),
  SponsorCategory.chapter => null,
};

/// Gives the [Slider] in [child] a track that also paints [segments],
/// positioned against [total], exactly inside the slider's own track rect.
class SegmentMarks extends StatelessWidget {
  /// Creates the marks.
  const new({
    required this.segments,
    required this.total,
    required this.child,
    super.key,
  });

  /// Segments to mark.
  final List<SponsorSegment> segments;

  /// Length of the item.
  final Duration total;

  /// The slider.
  final Widget child;

  @override
  Widget build(BuildContext context) => SliderTheme(
    data: SliderTheme.of(context)
        .copyWith(trackShape: _MarkedTrack(segments, total)),
    child: child,
  );
}

class _MarkedTrack extends RoundedRectSliderTrackShape {
  const new(this.segments, this.total);

  final List<SponsorSegment> segments;
  final Duration total;

  static const double _pointWidth = 3;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );
    final ms = total.inMilliseconds;
    if (ms <= 0) return;
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    double x(Duration d) =>
        track.left + track.width * (d.inMilliseconds / ms).clamp(0, 1);
    for (final s in segments) {
      final color = segmentColor(s.category);
      if (color == null) continue;
      final left = x(s.start);
      final right = s.action == SegmentAction.poi
          ? left + _pointWidth
          : x(s.end);
      context.canvas.drawRect(
        Rect.fromLTRB(left, track.top, right, track.bottom),
        Paint()..color = color,
      );
    }
  }
}
