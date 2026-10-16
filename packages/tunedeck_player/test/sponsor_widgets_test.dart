import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/harness.dart';

const _sponsor = SponsorSegment(
  category: SponsorCategory.sponsor,
  action: SegmentAction.skip,
  start: Duration(seconds: 10),
  end: Duration(seconds: 40),
  uuid: 's',
);
const _highlight = SponsorSegment(
  category: SponsorCategory.poiHighlight,
  action: SegmentAction.poi,
  start: Duration(seconds: 90),
  end: Duration(seconds: 90),
  uuid: 'h',
);
const _chapter = SponsorSegment(
  category: SponsorCategory.chapter,
  action: SegmentAction.chapter,
  start: Duration.zero,
  end: Duration(seconds: 100),
);

void main() {
  late Rig rig;

  Future<void> open(WidgetTester tester, List<SponsorSegment> segs) async {
    rig = Rig();
    addTearDown(rig.dispose);
    rig.backend.segments['fake-1'] = segs;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            SponsorSkipSnackbars(controller: rig.controller, child: child!),
        home: NowPlayingScreen(controller: rig.controller),
      ),
    );
    await rig.playAll(tester);
    await tester.pump();
  }

  testWidgets('marks on the seek bar, highlight button, chapter label', (
    tester,
  ) async {
    await open(tester, [_chapter, _sponsor, _highlight]);
    final marks = tester.widget<SegmentMarks>(find.byType(SegmentMarks));
    expect(marks.segments.map((s) => s.uuid), ['', 's', 'h']);
    expect(marks.total, const Duration(minutes: 3));
    expect(find.text('Chapter'), findsOneWidget);
    await tester.tap(find.text('Jump to highlight'));
    await tester.pump();
    expect(rig.engine.seeks.last, const Duration(seconds: 90));
  });

  testWidgets('no segments: no marks, no highlight button', (tester) async {
    await open(tester, const []);
    expect(find.byType(SegmentMarks), findsNothing);
    expect(find.text('Jump to highlight'), findsNothing);
  });

  testWidgets('a skip shows "Skipped Sponsor" with Undo', (tester) async {
    await open(tester, [_sponsor]);
    rig.engine.emitPosition(const Duration(seconds: 12));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Skipped Sponsor'), findsOneWidget);
    // With an action, SnackBars persist by default: this one must not.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Skipped Sponsor'), findsNothing);
    rig.engine.emitPosition(const Duration(seconds: 45));
    rig.engine.emitPosition(const Duration(seconds: 12));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(rig.engine.seeks.last, const Duration(seconds: 10));
  });

  test('colours: one per category, chapters have none', () {
    expect(segmentColor(SponsorCategory.sponsor), isNotNull);
    expect(segmentColor(SponsorCategory.chapter), isNull);
    final colours = {
      for (final c in SponsorCategory.values)
        if (segmentColor(c) case final Color col) col,
    };
    expect(colours, hasLength(SponsorCategory.values.length - 1));
  });
}
