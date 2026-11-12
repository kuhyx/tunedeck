import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/harness.dart';
import 'support/scripted_backend.dart';

const _dubFile = LocalTrack(
  path: '/m/dub.m4a',
  title: 'Dubbed file',
  source: TrackSource.youtube,
  videoId: 'fake-9',
  acont: 'dubbed-auto',
  aiDub: true,
);

void main() {
  group('handler', () {
    late ScriptedBackend backend;
    late FakeEngine engine;
    late TunedeckAudioHandler handler;
    late List<QueueItem> dubs;

    setUp(() {
      backend = ScriptedBackend()..aiDubbed.add('fake-1');
      engine = FakeEngine();
      handler = TunedeckAudioHandler(
        backend,
        engine,
        localUrlFor: (t) => Uri.file(t.path),
      );
      dubs = [];
      handler.aiDubs.listen(dubs.add);
    });

    tearDown(() => handler.dispose());

    List<YoutubeItem> items() => [
      for (final t in backend.tracks) YoutubeItem(t),
    ];

    test('an AI-dubbed stream is announced once and flagged', () async {
      final q = items();
      await handler.setItems(q);
      await pumpEventQueue();
      expect(dubs.map((i) => i.id), ['yt:fake-1']);
      expect(handler.isAiDub(q[0]), isTrue);
      await handler.skipToNext();
      await pumpEventQueue();
      expect(dubs, hasLength(1), reason: 'fake-2 has an original track');
      expect(handler.isAiDub(q[1]), isFalse);
    });

    test('a failed open and its retry announce it once', () async {
      engine.loadFailures.add(Exception('HTTP 403'));
      await handler.setItems(items());
      await pumpEventQueue();
      expect(backend.extractModes, contains(ExtractMode.ytdlp));
      expect(dubs, hasLength(1));
    });

    test('a mid-play recovery does not announce it again', () async {
      await handler.setItems(items());
      engine.emitError(Exception('expired'));
      await pumpEventQueue();
      expect(backend.extractModes, contains(ExtractMode.ytdlp));
      expect(dubs, hasLength(1));
    });

    test('playing it again is a new playback start', () async {
      await handler.setItems(items());
      await handler.setItems(items());
      await pumpEventQueue();
      expect(dubs, hasLength(2));
    });

    test('a dubbed download gets the flag but no announcement', () async {
      const item = LocalItem(_dubFile);
      await handler.setItems([item]);
      await pumpEventQueue();
      expect(handler.isAiDub(item), isTrue);
      expect(dubs, isEmpty);
    });
  });

  group('badge', () {
    late Rig rig;

    Future<void> play(WidgetTester tester, Widget Function() child) async {
      rig = Rig();
      addTearDown(rig.dispose);
      rig.backend.aiDubbed.add('fake-1');
      await tester.pumpWidget(app(child()));
      await rig.playAll(tester);
      await tester.pump();
    }

    testWidgets('now playing heading and queue row carry "AI dub"', (
      tester,
    ) async {
      rig = Rig();
      addTearDown(rig.dispose);
      rig.backend.aiDubbed.add('fake-1');
      await tester.pumpWidget(
        app(NowPlayingScreen(controller: rig.controller)),
      );
      await rig.playAll(tester);
      await tester.pump();
      // Heading + queue entry 0; the other four tracks are originals.
      expect(find.byType(AiDubBadge), findsNWidgets(2));
      expect(find.text('AI dub'), findsNWidgets(2));
    });

    testWidgets('mini player carries it too', (tester) async {
      await play(
        tester,
        () => Column(
          children: [
            const Expanded(child: SizedBox()),
            MiniPlayer(controller: rig.controller),
          ],
        ),
      );
      expect(find.byType(AiDubBadge), findsOneWidget);
    });

    testWidgets('no badge for an original track', (tester) async {
      rig = Rig();
      addTearDown(rig.dispose);
      await tester.pumpWidget(
        app(NowPlayingScreen(controller: rig.controller)),
      );
      await rig.playAll(tester);
      await tester.pump();
      expect(find.byType(AiDubBadge), findsNothing);
    });

    testWidgets('uses the warning status fill from the design system', (
      tester,
    ) async {
      await tester.pumpWidget(app(const AiDubBadge()));
      final box = tester.widget<Container>(
        find.descendant(
          of: find.byType(AiDubBadge),
          matching: find.byType(Container),
        ),
      );
      final deco = box.decoration! as BoxDecoration;
      final ctx = tester.element(find.byType(AiDubBadge));
      expect(deco.color, ctx.statusColors.warning);
    });
  });
}
