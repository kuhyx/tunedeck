import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/harness.dart';

Widget _bar(Rig rig, {VoidCallback? onOpen}) => app(
  Column(
    children: [
      const Expanded(child: SizedBox()),
      MiniPlayer(controller: rig.controller, onOpen: onOpen),
    ],
  ),
);

void main() {
  late Rig rig;
  // Built inside each test body: subscriptions made in setUp live in the
  // real zone and never see testWidgets' fake-async microtasks.
  void init() {
    rig = Rig();
    addTearDown(rig.dispose);
  }

  testWidgets('hidden until something is queued', (tester) async {
    init();
    await tester.pumpWidget(_bar(rig));
    expect(find.byType(InkWell), findsNothing);
    await rig.playAll(tester);
    expect(find.text('Fake song 1'), findsOneWidget);
    expect(find.text('Fake Artist'), findsOneWidget);
  });

  testWidgets('play/pause and next buttons drive the player', (tester) async {
    init();
    await tester.pumpWidget(_bar(rig));
    await rig.playAll(tester);
    rig.engine.emitPosition(const Duration(seconds: 90));
    await tester.pump();
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, closeTo(0.5, 0.01));
    await tester.tap(find.bySemanticsLabel('Pause'));
    await tester.pump();
    expect(rig.engine.playing, isFalse);
    await tester.pump();
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Next'));
    await tester.pump();
    expect(find.text('Fake song 2'), findsOneWidget);
  });

  testWidgets('activating the bar pushes now-playing; Escape pops', (
    tester,
  ) async {
    init();
    await tester.pumpWidget(_bar(rig));
    await rig.playAll(tester);
    await tester.tap(find.text('Fake song 1'));
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingScreen), findsNothing);
  });

  testWidgets('onOpen overrides the route push', (tester) async {
    init();
    var opened = 0;
    await tester.pumpWidget(_bar(rig, onOpen: () => opened++));
    await rig.playAll(tester);
    await tester.tap(find.text('Fake song 1'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.byType(NowPlayingScreen), findsNothing);
  });

  testWidgets('bar is keyboard-reachable (Tab + Enter opens)', (tester) async {
    init();
    var opened = 0;
    await tester.pumpWidget(_bar(rig, onOpen: () => opened++));
    await rig.playAll(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, 1);
  });

  testWidgets('artwork falls back to a placeholder on load errors', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const Artwork(
          item: YoutubeItem(
            Track(
              videoId: 'v',
              title: 'T',
              thumbnail: 'https://i.invalid/x.jpg',
            ),
          ),
          size: 48,
        ),
      ),
    );
    expect(find.byType(Image), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.music_note), findsOneWidget);
  });

  testWidgets('opens by a stable label, whatever the title', (tester) async {
    init();
    var opened = 0;
    await tester.pumpWidget(_bar(rig, onOpen: () => opened++));
    await rig.playAll(tester);
    expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('^Open now playing')), findsOneWidget);
    handle.dispose();
    await tester.tap(find.byKey(const ValueKey('mini-player')));
    expect(opened, 1);
  });
}
