/// SponsorBlock's category colours.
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
