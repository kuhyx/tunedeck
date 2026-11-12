import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/widgets/seek_bar.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/harness.dart';

void main() {
  late Rig rig;

  Future<void> open(WidgetTester tester, {bool youtube = true}) async {
    rig = Rig(youtube: youtube);
    addTearDown(rig.dispose);
    await tester.pumpWidget(app(NowPlayingScreen(controller: rig.controller)));
    await rig.playAll(tester);
    await tester.pump();
  }

  testWidgets('empty state then title, artist and queue', (tester) async {
    rig = Rig();
    addTearDown(rig.dispose);
    await tester.pumpWidget(app(NowPlayingScreen(controller: rig.controller)));
    expect(find.text('Fake song 1'), findsNothing);
    await rig.playAll(tester);
    await tester.pump();
    expect(find.text('Fake song 1'), findsWidgets);
    expect(find.byKey(const ValueKey('now-playing-queue-header')), findsOne);
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget);
  });

  testWidgets('transport buttons and queue tiles', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Next'));
    await tester.pump();
    expect(rig.controller.index, 1);
    await tester.tap(find.bySemanticsLabel('Previous'));
    await tester.pump();
    expect(rig.controller.index, 0);
    await tester.tap(find.bySemanticsLabel('Shuffle'));
    await tester.pump();
    expect(rig.controller.shuffle, isTrue);
    await tester.tap(find.bySemanticsLabel('Repeat off'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Repeat all'));
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.repeat_one), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Pause'));
    await tester.pump();
    expect(rig.engine.playing, isFalse);
    final entry = rig.controller.entries.firstWhere((e) => e.index == 2);
    final tile = find.byKey(ValueKey(entry.id));
    await tester.scrollUntilVisible(tile, 100);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pump();
    expect(rig.controller.index, 2);
  });

  testWidgets('seek bar seeks and shows times', (tester) async {
    await open(tester);
    rig.engine.emitPosition(const Duration(seconds: 30));
    await tester.pump();
    expect(find.text('0:30'), findsOneWidget);
    expect(find.text('3:00'), findsOneWidget);
    await tester.tap(find.byType(Slider));
    await tester.pump();
    expect(rig.engine.seeks.last.inSeconds, closeTo(90, 2));
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.semanticFormatterCallback!(61000), '1:01');
  });

  testWidgets('like toggles; a failure shows an error', (tester) async {
    await open(tester);
    expect(find.bySemanticsLabel('Like'), findsOneWidget);
    rig.backend.rateFailures.add(
      const BackendException(ErrorCode.notLoggedIn, 'log in first'),
    );
    await tester.tap(find.bySemanticsLabel('Like'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('log in first'), findsOneWidget);
    expect(find.bySemanticsLabel('Like'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Like'));
    await tester.pump();
    expect(find.bySemanticsLabel('Remove like'), findsOneWidget);
    expect(rig.backend.ratings.last.$2, Rating.like);
  });

  testWidgets('no like button without YouTube', (tester) async {
    await open(tester, youtube: false);
    expect(find.bySemanticsLabel('Like'), findsNothing);
    expect(find.bySemanticsLabel('Remove like'), findsNothing);
  });

  testWidgets('media keys drive playback', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackNext);
    await tester.pump();
    expect(rig.controller.index, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackPrevious);
    await tester.pump();
    expect(rig.controller.index, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
    await tester.pump();
    expect(rig.engine.playing, isFalse);
  });

  testWidgets('wide window shows player and queue side by side', (
    tester,
  ) async {
    setSize(tester, const Size(1366, 768));
    await open(tester);
    expect(find.byType(VerticalDivider), findsOneWidget);
    expect(find.byKey(ValueKey(rig.controller.entries[4].id)), findsOneWidget);
  });

  testWidgets('short window uses the small artwork', (tester) async {
    setSize(tester, const Size(400, 600));
    await open(tester);
    final art = tester.widget<Artwork>(find.byType(Artwork).first);
    expect(art.size, 192);
  });

  test('formatDuration', () {
    expect(formatDuration(const Duration(seconds: 5)), '0:05');
    expect(formatDuration(const Duration(hours: 1, seconds: 65)), '1:01:05');
  });
}
