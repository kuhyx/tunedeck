import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';
import 'support/search_sort_support.dart';

void main() {
  group('a sorted merge keeps the row being read in place', () {
    // Page 0: 30 rows, views falling. Page 1: 20 bigger hits, all of which
    // sort above every page-0 row (far more than a screen plus cache).
    Track row(String p, int i, int views) => Track(
      videoId: '${p.toLowerCase()}-$i',
      title: '$p $i',
      viewCount: views,
    );
    late FlakyBackend b;
    late Completer<void> gate;

    Finder tile(String title) =>
        find.ancestor(of: find.text(title), matching: find.byType(TrackTile));
    Finder list() => find
        .ancestor(
          of: find.byType(TrackTile).first,
          matching: find.byType(Scrollable),
        )
        .first;

    /// Title and top of the first row wholly inside the list.
    (String, double) firstFullyVisible(WidgetTester tester) {
      final view = tester.getRect(list());
      final rows = [
        for (final t in tester.widgetList<TrackTile>(find.byType(TrackTile)))
          (t.track.title, tester.getRect(find.byWidget(t))),
      ]..retainWhere((r) => r.$2.top >= view.top && r.$2.bottom <= view.bottom);
      rows.sort((x, y) => x.$2.top.compareTo(y.$2.top));
      return (rows.first.$1, rows.first.$2.top);
    }

    Future<void> sortedByViews(WidgetTester tester) async {
      gate = Completer<void>();
      b = FlakyBackend()
        ..youtubePages = [
          Listing(
            items: [for (var i = 0; i < 30; i++) row('P', i, 1000 - i)],
            nextPage: 1,
          ),
          Listing(items: [for (var i = 0; i < 20; i++) row('Q', i, 9000 - i)]),
        ]
        ..youtubeGates[1] = gate.future;
      await youtubeFor(tester, 'Fake', backend: b, size: const Size(800, 600));
      await pick(tester, 'Sort: Relevance', 'View count');
    }

    testWidgets('after scrolling, page 1 lands without moving it', (
      tester,
    ) async {
      await sortedByViews(tester);
      await tester.drag(list(), const Offset(0, -1700));
      // Page 1 waits: its spinner never settles, so pump past the fling.
      await tester.pump(const Duration(seconds: 2));
      expect(b.calls, contains('searchYoutube:Fake/videos/p1/sort=viewCount'));
      final (title, top) = firstFullyVisible(tester);
      expect(title, isNot('P 0'));
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.getRect(tile(title)).top, closeTo(top, 1));
      // The new rows are above it, the biggest hit first at the very top.
      await tester.fling(list(), const Offset(0, 20000), 5000);
      await tester.pumpAndSettle();
      final view = tester.getRect(list());
      expect(tester.getRect(tile('Q 0')).top, closeTo(view.top, 1));
      expect(firstFullyVisible(tester).$1, 'Q 0');
    });

    testWidgets('a finger still dragging keeps moving the list', (
      tester,
    ) async {
      await sortedByViews(tester);
      final drag = await tester.startGesture(tester.getCenter(list()));
      for (var i = 0; i < 17; i++) {
        await drag.moveBy(const Offset(0, -100));
        await tester.pump();
      }
      expect(b.calls, contains('searchYoutube:Fake/videos/p1/sort=viewCount'));
      final (title, top) = firstFullyVisible(tester);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(tester.getRect(tile(title)).top, closeTo(top, 1));
      await drag.moveBy(const Offset(0, -40));
      await tester.pump();
      expect(tester.getRect(tile(title)).top, closeTo(top - 40, 1));
      await drag.up();
      await tester.pumpAndSettle();
    });
  });
}
