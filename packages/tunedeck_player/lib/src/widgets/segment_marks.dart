/// Coloured SponsorBlock marks in the seek bar's track.
library;

import 'package:design_system/design_system.dart';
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

/// Marks [segments] in the track of the [Slider] in [child], each at its share
/// of [total].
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
  Widget build(BuildContext context) {
    final ms = total.inMilliseconds;
    double share(Duration d) => (d.inMilliseconds / ms).clamp(0, 1);
    return AppSliderMarks(
      marks: [
        if (ms > 0)
          for (final s in segments)
            if (segmentColor(s.category) case final Color color)
              (
                start: share(s.start),
                // A point has no length: the part keeps it in sight.
                end: share(s.action == SegmentAction.poi ? s.start : s.end),
                color: color,
              ),
      ],
      child: child,
    );
  }
}
