import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/harness.dart';

void main() {
  late Rig rig;
  final radios = <String>[];
  var saves = 0;

  Future<void> open(
    WidgetTester tester, {
    bool callbacks = true,
    bool play = true,
  }) async {
    rig = Rig();
    radios.clear();
    saves = 0;
    addTearDown(rig.dispose);
    await tester.pumpWidget(
      app(
        NowPlayingScreen(
          controller: rig.controller,
          onStartRadio: callbacks
              ? (context, track) {
                  expect(context.mounted, isTrue);
                  radios.add(track.videoId);
                }
              : null,
          onSaveQueue: callbacks ? (context) => saves++ : null,
        ),
      ),
    );
    if (play) await rig.playAll(tester);
    await tester.pump();
  }

  testWidgets('Start radio from the playing YouTube track', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Start radio'));
    await tester.pump();
    expect(radios, ['fake-1']);
  });

  testWidgets('Save queue as playlist hands over to the app', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Save queue as playlist'));
    await tester.pump();
    expect(saves, 1);
  });

  testWidgets('no callbacks, or nothing queued: no actions', (tester) async {
    await open(tester, callbacks: false);
    expect(find.bySemanticsLabel('Start radio'), findsNothing);
    expect(find.bySemanticsLabel('Save queue as playlist'), findsNothing);
    await open(tester, play: false);
    expect(find.bySemanticsLabel('Start radio'), findsNothing);
    expect(find.bySemanticsLabel('Save queue as playlist'), findsNothing);
  });

  testWidgets('a non-YouTube item has no radio, the queue still saves', (
    tester,
  ) async {
    await open(tester, play: false);
    await rig.controller.playItems([
      const LocalItem(
        LocalTrack(path: '/m/a.m4a', title: 'A', source: TrackSource.local),
      ),
    ]);
    await tester.pump();
    expect(find.bySemanticsLabel('Start radio'), findsNothing);
    expect(find.bySemanticsLabel('Save queue as playlist'), findsOneWidget);
  });

  testWidgets('the queue header shows when a radio runs', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('now-playing-radio')), findsNothing);
    await rig.controller.playItems(
      [for (final t in rig.backend.tracks) YoutubeItem(t)],
      extender: (_) async => const [],
      radioTag: 'RD1',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('now-playing-radio')), findsOneWidget);
    expect(find.bySemanticsLabel('Radio'), findsOneWidget);
    await rig.playAll(tester); // a new queue ends the radio
    await tester.pump();
    expect(find.byKey(const ValueKey('now-playing-radio')), findsNothing);
  });
}
