/// Keeps the row being read in place while a list's rows change under it.
library;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:tunedeck_library/src/track_tile.dart';

/// Layout slack (logical px) when comparing row edges and offsets.
const double _slackPx = 0.5;

/// `(videoId, scroll offset of its top)` of each laid-out row of [scroll]:
/// those from the top of the screen down first, top first, then those above
/// it, nearest first. Offsets come from the last layout, so they hold even if
/// the scroll offset moved since (a drag between two frames).
List<(String, double)> rowsFromTop(ScrollController scroll) {
  if (!scroll.hasClients) return const [];
  final pixels = scroll.position.pixels;
  final found = <(String, double)>[];
  void visit(Element e) {
    final w = e.widget;
    if (w is! TrackTile) {
      e.visitChildElements(visit);
      return;
    }
    final box = e.renderObject;
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    final offset = viewport?.getOffsetToReveal(box, 0).offset;
    if (offset != null) found.add((w.track.videoId, offset));
  }

  scroll.position.context.storageContext.visitChildElements(visit);
  bool above(double offset) => offset < pixels - _slackPx;
  return found..sort((a, b) {
    final (x, y) = (above(a.$2), above(b.$2));
    if (x != y) return x ? 1 : -1;
    return x ? b.$2.compareTo(a.$2) : a.$2.compareTo(b.$2);
  });
}

/// After the rows changed, rebases [scroll] so the first of [fromTop] (taken
/// before the change) that is still [shown] stays at the same height, and
/// returns it as the new anchor (`correctBy` keeps a drag or fling going).
/// At the very top nothing is held: rows sorted above the first one show up
/// there. Null: the list starts at the top.
String? rebaseAnchor(
  ScrollController scroll,
  List<(String, double)> fromTop,
  Set<String> shown,
  String? anchor,
) {
  if (!scroll.hasClients) return anchor;
  final pos = scroll.position;
  if (pos.pixels <= pos.minScrollExtent + _slackPx) {
    pos.correctBy(-pos.pixels);
    return null;
  }
  for (final (id, offset) in fromTop) {
    if (shown.contains(id)) {
      // Its top becomes scroll offset 0; shift the scroll offset by as much.
      pos.correctBy(-offset);
      return id;
    }
  }
  // No laid-out row survived: keep the anchor while it is shown, else start
  // over at the top.
  if (anchor != null && !shown.contains(anchor)) {
    pos.correctBy(-pos.pixels);
    return null;
  }
  return anchor;
}
