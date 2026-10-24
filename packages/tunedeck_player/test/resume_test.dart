import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

const _ep = Episode(
  guid: 'g1',
  feedUrl: 'https://f.invalid/rss',
  title: 'Episode',
  audioUrl: 'https://f.invalid/ep.mp3',
  durationS: 3600,
);

const _talk = Track(
  videoId: 'talk',
  title: 'Long talk',
  artists: ['Speaker'],
  durationS: 3600,
);

Duration s(int seconds) => Duration(seconds: seconds);

void main() {
  late ScriptedBackend backend;
  late FakeEngine engine;
  late MemoryQueueStore store;
  late TunedeckAudioHandler handler;

  setUp(() {
    backend = ScriptedBackend()..tracks.add(_talk);
    engine = FakeEngine()..length = const Duration(hours: 1);
    store = MemoryQueueStore();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
      store: store,
      saveDelay: const Duration(hours: 1), // only pauses / ticks save
    );
  });

  tearDown(() => handler.dispose());

  test('an episode opens at its saved position, without a seek', () async {
    backend.positions['rss:g1'] = s(323);
    await handler.setItems([const EpisodeItem(_ep)]);
    expect(engine.sources.single.at, s(323));
    expect(engine.seeks, isEmpty);
    expect(engine.playing, isTrue);
  });

  test('a long YouTube video resumes; a music track starts at 0', () async {
    backend.positions['yt:talk'] = s(600);
    backend.positions['yt:fake-1'] = s(60); // never written for music
    await handler.setItems([const YoutubeItem(_talk)]);
    expect(engine.sources.last.at, s(600));
    await handler.setItems([YoutubeItem(backend.tracks[0])]);
    expect(engine.sources.last.at, isNull);
    expect(backend.positionLookups, ['yt:talk']); // no lookup for music
  });

  test('a short track never stores a position', () async {
    engine.length = const Duration(minutes: 3);
    await handler.setItems([YoutubeItem(backend.tracks[0])]);
    engine.emitPosition(s(90));
    await handler.pause();
    await pumpEventQueue();
    expect(backend.positions, isEmpty);
  });

  test('leaving an episode remembers it; coming back resumes', () async {
    await handler.setItems([
      const EpisodeItem(_ep),
      YoutubeItem(backend.tracks[0]),
    ]);
    engine
      ..emitPosition(s(1000)) // a 5 s checkpoint
      ..emitPosition(s(1003));
    await handler.skipToNext();
    await pumpEventQueue();
    expect(backend.positions['rss:g1'], s(1003));
    await handler.skipToQueueItem(0);
    expect(engine.sources.last.at, s(1003));
  });

  test('coming straight back waits for the leave-save', () async {
    await handler.setItems([
      const EpisodeItem(_ep),
      YoutubeItem(backend.tracks[0]),
    ]);
    final gate = Completer<void>();
    backend.positionSaveGate = gate.future;
    engine.emitPosition(s(1003));
    await handler.skipToNext();
    final back = handler.skipToQueueItem(0);
    await pumpEventQueue();
    gate.complete();
    await back;
    expect(engine.sources.last.at, s(1003));
  });

  test('every 5 s of playback saves the queue and the position', () async {
    await handler.setItems([const EpisodeItem(_ep)]);
    for (var t = 1; t <= 12; t++) {
      engine.emitPosition(s(t));
    }
    await pumpEventQueue();
    expect([for (final x in store.saves) x.position], [s(5), s(10)]);
    expect(backend.positions['rss:g1'], s(10));
  });

  test('a finished item (last 30 s or 95 %) is cleared', () async {
    backend.positions['rss:g1'] = s(100);
    await handler.setItems([const EpisodeItem(_ep)]);
    engine.emitPosition(const Duration(minutes: 59, seconds: 40));
    await handler.pause();
    await pumpEventQueue();
    expect(backend.positions, isEmpty);
  });

  test('a completed item is cleared', () async {
    await handler.setItems([const EpisodeItem(_ep)]);
    engine.emitPosition(s(200));
    await handler.pause();
    await pumpEventQueue();
    expect(backend.positions['rss:g1'], s(200));
    engine.emitState(EngineState.completed);
    await pumpEventQueue();
    expect(backend.positions, isEmpty);
  });

  test('a save while the resumed item opens keeps its start', () async {
    final gate = Completer<void>();
    backend
      ..positions['yt:talk'] = s(600)
      ..extractGate = gate.future;
    final loading = handler.setItems([const YoutubeItem(_talk)]);
    await pumpEventQueue();
    expect(handler.resolving, isTrue);
    expect(handler.snapshot.position, s(600));
    gate.complete();
    await loading;
  });

  test('a failing position store never breaks playback', () async {
    backend.positionError = const BackendException(ErrorCode.internal, 'x');
    await handler.setItems([const EpisodeItem(_ep)]);
    engine.emitPosition(s(30));
    await handler.pause();
    await pumpEventQueue();
    expect(engine.sources.single.at, isNull);
  });

  group('a seek is saved once it settles', () {
    // Fake time (testWidgets) for the debounce; everything built in its zone.
    late ScriptedBackend b;
    late FakeEngine eng;
    late MemoryQueueStore st;
    late TunedeckAudioHandler h;

    Future<void> start(WidgetTester tester) async {
      b = ScriptedBackend();
      eng = FakeEngine()..length = const Duration(hours: 1);
      st = MemoryQueueStore();
      h = TunedeckAudioHandler(
        b,
        eng,
        localUrlFor: (t) => Uri.file(t.path),
        store: st,
        saveDelay: const Duration(hours: 1), // only pauses / ticks / seeks
      );
      // Disposed after the test body: awaiting it under fake time hangs.
      addTearDown(h.dispose);
      await h.setItems([const EpisodeItem(_ep)]);
    }

    testWidgets('paused: rapid seeks save the last spot once', (tester) async {
      await start(tester);
      eng.emitPosition(s(7));
      await h.pause();
      await tester.pump();
      expect(st.saves.last.position, s(7));
      final (saves, positionSaves) = (st.saves.length, b.positionSaves.length);
      // A scrub / repeated double-taps: one seek every 100 ms.
      for (final to in [s(30), s(20), s(1), Duration.zero, s(3)]) {
        await h.seek(to);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(st.saves, hasLength(saves)); // still settling
      await tester.pump(const Duration(milliseconds: 600));
      expect(st.saves, hasLength(saves + 1));
      expect(st.saves.last.position, s(3));
      expect(b.positionSaves.skip(positionSaves), [('rss:g1', s(3))]);
      await tester.pump(const Duration(seconds: 5));
      expect(st.saves, hasLength(saves + 1));
    });

    testWidgets('playing: a seek saves once, not again on the tick', (
      tester,
    ) async {
      await start(tester);
      eng.emitPosition(s(2));
      await tester.pump();
      final saves = st.saves.length;
      await h.seek(s(100));
      eng.emitPosition(s(100)); // the engine reports the new playhead
      await tester.pump(const Duration(milliseconds: 600));
      eng.emitPosition(s(101));
      await tester.pump();
      expect([for (final x in st.saves.skip(saves)) x.position], [s(100)]);
      expect(b.positions['rss:g1'], s(100));
    });
  });
}
