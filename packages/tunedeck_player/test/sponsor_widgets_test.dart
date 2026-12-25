import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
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
    // The chapter is a label; the highlight is a point.
    expect(tester.widget<AppSliderMarks>(find.byType(AppSliderMarks)).marks, [
      (
        start: 10 / 180,
        end: 40 / 180,
        color: segmentColor(SponsorCategory.sponsor)!,
      ),
      (
        start: 0.5,
        end: 0.5,
        color: segmentColor(SponsorCategory.poiHighlight)!,
      ),
    ]);
    expect(find.text('Chapter'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sponsor-jump-highlight')));
    await tester.pump();
    expect(rig.engine.seeks.last, const Duration(seconds: 90));
  });

  testWidgets('no segments: no marks, no highlight button', (tester) async {
    await open(tester, const []);
    expect(find.byType(SegmentMarks), findsNothing);
    expect(find.byKey(const ValueKey('sponsor-jump-highlight')), findsNothing);
  });

  testWidgets('a skip shows the sponsor-coloured skip icon with undo', (
    tester,
  ) async {
    const notice = ValueKey('sponsor-skip-notice');
    await open(tester, [_sponsor]);
    rig.engine.emitPosition(const Duration(seconds: 12));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(notice), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byKey(notice)).color,
      segmentColor(SponsorCategory.sponsor),
    );
    expect(find.bySemanticsLabel('Skipped Sponsor'), findsOneWidget);
    // The notice must go away on its own.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(notice), findsNothing);
    rig.engine.emitPosition(const Duration(seconds: 45));
    rig.engine.emitPosition(const Duration(seconds: 12));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const ValueKey('sponsor-skip-undo')));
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
