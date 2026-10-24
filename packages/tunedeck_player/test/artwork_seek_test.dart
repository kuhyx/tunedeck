import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_player/src/widgets/artwork_seek_gestures.dart';
import 'package:tunedeck_player/src/widgets/scrub_ramp.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/harness.dart';

void main() {
  late Rig rig;

  Future<void> open(WidgetTester tester, Duration at) async {
    rig = Rig();
    addTearDown(rig.dispose);
    await tester.pumpWidget(app(NowPlayingScreen(controller: rig.controller)));
    await rig.playAll(tester);
    await tester.pump();
    rig.engine.emitPosition(at);
    await tester.pump();
  }

  Rect art(WidgetTester tester) =>
      tester.getRect(find.byType(ArtworkSeekGestures));
  Offset right(WidgetTester t) => art(t).centerRight - const Offset(20, 0);
  Offset left(WidgetTester t) => art(t).centerLeft + const Offset(20, 0);

  Future<void> doubleTap(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(at);
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 2));

  Matcher near(int seconds) => isA<Duration>().having(
    (d) => d.inMilliseconds / 1000,
    'seconds',
    closeTo(seconds, 0.3),
  );

  testWidgets('double-tap right +5 s, left -5 s', (tester) async {
    await open(tester, const Duration(seconds: 60));
    await doubleTap(tester, right(tester));
    expect(rig.engine.seeks.last, near(65));
    expect(find.text('+5 s'), findsOneWidget);
    await settle(tester);
    expect(find.text('+5 s'), findsNothing);
    rig.engine.emitPosition(const Duration(seconds: 60));
    await doubleTap(tester, left(tester));
    expect(rig.engine.seeks.last, near(55));
    expect(find.text('−5 s'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('double-taps clamp at 0 and at the end', (tester) async {
    await open(tester, const Duration(seconds: 2));
    await doubleTap(tester, left(tester));
    expect(rig.engine.seeks.last, Duration.zero);
    await settle(tester);
    rig.engine.emitPosition(const Duration(minutes: 2, seconds: 58));
    await doubleTap(tester, right(tester));
    // Never the full length: the engine finishes the item itself.
    expect(
      rig.engine.seeks.last,
      const Duration(minutes: 3) - fastForwardMargin,
    );
    await settle(tester);
  });

  testWidgets('a burst of double-taps near the end stops short of it', (
    tester,
  ) async {
    // The device case: 3 taps (+15 s) from 14.1 s before the end.
    await open(
      tester,
      const Duration(minutes: 2, seconds: 45, milliseconds: 900),
    );
    for (var i = 0; i < 3; i++) {
      await doubleTap(tester, right(tester));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(
      rig.engine.seeks.last,
      const Duration(minutes: 3) - fastForwardMargin,
    );
    await settle(tester);
  });

  testWidgets('hold right near the end stops the margin short of it', (
    tester,
  ) async {
    await open(tester, const Duration(minutes: 2, seconds: 55));
    final g = await tester.startGesture(right(tester));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('2:59'), findsWidgets);
    await g.up();
    await tester.pump();
    expect(
      rig.engine.seeks.last,
      const Duration(minutes: 3) - fastForwardMargin,
    );
    await settle(tester);
  });

  testWidgets('repeated double-taps accumulate', (tester) async {
    await open(tester, const Duration(seconds: 30));
    for (var i = 0; i < 3; i++) {
      await doubleTap(tester, right(tester));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(rig.engine.seeks.last, near(45));
    expect(find.text('+15 s'), findsOneWidget);
    await settle(tester);
    rig.engine.emitPosition(const Duration(seconds: 45));
    await doubleTap(tester, left(tester));
    await doubleTap(tester, left(tester));
    expect(rig.engine.seeks.last, near(35));
    expect(find.text('−10 s'), findsOneWidget);
    await settle(tester);
  });

  testWidgets('hold scrubs on the 2/4/8/16x ramp, one seek on release', (
    tester,
  ) async {
    await open(tester, const Duration(seconds: 30));
    final seeks = rig.engine.seeks.length;
    final g = await tester.startGesture(right(tester));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
    await tester.pump();
    expect(find.text('2×'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:32'), findsOneWidget);
    expect(find.text('4×'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:36'), findsOneWidget);
    expect(find.text('8×'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:44'), findsOneWidget);
    expect(find.text('16×'), findsOneWidget);
    expect(rig.engine.seeks.length, seeks, reason: 'no seeks while held');
    await g.up();
    await tester.pump();
    expect(rig.engine.seeks.length, seeks + 1);
    expect(rig.engine.seeks.last, near(44));
    expect(find.text('16×'), findsNothing);
    await settle(tester);
  });

  testWidgets('hold left scrubs back and clamps at 0', (tester) async {
    await open(tester, const Duration(seconds: 10));
    final g = await tester.startGesture(left(tester));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('0:00'), findsWidgets);
    await g.up();
    await tester.pump();
    expect(rig.engine.seeks.last, Duration.zero);
    await settle(tester);
  });

  test('ramp: 2x, 4x, 8x for a second each, then 16x', () {
    Duration s(num x) => Duration(milliseconds: (x * 1000).round());
    expect(
      [
        for (final t in [0, 0.5, 1, 1.5, 2.5, 3, 9]) scrubRate(s(t)),
      ],
      [
        2, 2, 4, 4, 8, 16, 16, //
      ],
    );
    expect(scrubOffset(s(0.5)), s(1));
    expect(scrubOffset(s(1)), s(2));
    expect(scrubOffset(s(2)), s(6));
    expect(scrubOffset(s(3)), s(14));
    expect(scrubOffset(s(4)), s(30));
    expect(scrubOffset(-s(1)), Duration.zero);
  });
}
