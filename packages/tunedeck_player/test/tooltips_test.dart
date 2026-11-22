import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/harness.dart';

/// textgate: a tooltip is one word (no whitespace or sentence punctuation).
final _oneWord = RegExp(r'^[^\s.!?,;:]{1,20}$');

/// Every icon button on screen names its icon in one word.
void _expectOneWordTooltips(WidgetTester tester) {
  final tips = [
    for (final b in tester.widgetList<IconButton>(find.byType(IconButton)))
      b.tooltip,
  ];
  expect(tips, isNotEmpty);
  for (final t in tips) {
    expect(t, matches(_oneWord));
  }
}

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

void main() {
  late Rig rig;

  Future<void> open(WidgetTester tester) async {
    rig = Rig();
    addTearDown(rig.dispose);
    rig.backend.segments['fake-1'] = [_sponsor, _highlight];
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            SponsorSkipSnackbars(controller: rig.controller, child: child!),
        home: NowPlayingScreen(
          controller: rig.controller,
          onStartRadio: (_, _) {},
          onSaveQueue: (_) {},
        ),
      ),
    );
    await rig.playAll(tester);
    await tester.pump();
  }

  testWidgets('now playing: every icon button has a one-word tooltip', (
    tester,
  ) async {
    await open(tester);
    for (final word in [
      'Shuffle',
      'Previous',
      'Pause',
      'Next',
      'Repeat',
      'Like',
      'Radio',
      'Save-queue',
      'Highlight',
    ]) {
      expect(find.byTooltip(word), findsOneWidget, reason: word);
    }
    _expectOneWordTooltips(tester);
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(find.byTooltip('Play'), findsOneWidget);
  });

  testWidgets('the sponsor skip notice names its undo button', (tester) async {
    await open(tester);
    rig.engine.emitPosition(const Duration(seconds: 12));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byTooltip('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('mini player: long-press shows the one-word tooltip', (
    tester,
  ) async {
    rig = Rig();
    addTearDown(rig.dispose);
    await tester.pumpWidget(
      app(
        Column(
          children: [
            const Expanded(child: SizedBox()),
            MiniPlayer(controller: rig.controller),
          ],
        ),
      ),
    );
    await rig.playAll(tester);
    _expectOneWordTooltips(tester);
    expect(find.text('Next'), findsNothing);
    await tester.longPress(find.byTooltip('Next'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Next'), findsOneWidget);
    // Let the tooltip's dismiss timer run out.
    await tester.pump(const Duration(seconds: 2));
  });
}
