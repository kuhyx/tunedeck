import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

void main() {
  late ScriptedBackend backend;
  late FakeEngine engine;
  late TunedeckAudioHandler handler;

  List<QueueItem> yt(int n) => [
    for (final t in backend.tracks.take(n)) YoutubeItem(t),
  ];

  setUp(() {
    backend = ScriptedBackend();
    engine = FakeEngine();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
    );
  });

  tearDown(() => handler.dispose());

  test('the next stream is extracted while the current one plays', () async {
    await handler.setItems(yt(2));
    await pumpEventQueue();
    expect(backend.extracted, ['fake-1', 'fake-2']);
    engine.emitState(EngineState.completed);
    await pumpEventQueue();
    // The transition reuses the prefetched stream: no extraction gap.
    expect(backend.extracted, ['fake-1', 'fake-2']);
    expect(engine.sources.last.uri.query, 'n=2');
    expect(handler.playbackState.value.queueIndex, 1);
  });

  test('a prefetched stream the engine rejects is extracted again', () async {
    await handler.setItems(yt(2));
    await pumpEventQueue();
    engine.loadFailures.add(Exception('HTTP 403'));
    engine.emitState(EngineState.completed);
    await pumpEventQueue();
    expect(backend.extracted, ['fake-1', 'fake-2', 'fake-2']);
    expect(engine.sources.last.uri.query, 'n=3');
  });

  test('a failed prefetch is silent and retried at the transition', () async {
    final errors = <PlayerError>[];
    handler.errors.listen(errors.add);
    await handler.setItems(yt(1));
    backend.extractFailures.add(
      const BackendException(ErrorCode.extractFailed, 'flaky'),
    );
    await handler.addItems([YoutubeItem(backend.tracks[1])]);
    await pumpEventQueue();
    expect(backend.extracted, ['fake-1', 'fake-2']);
    expect(errors, isEmpty);
    engine.emitState(EngineState.completed);
    await pumpEventQueue();
    expect(backend.extracted, ['fake-1', 'fake-2', 'fake-2']);
    expect(engine.sources.last.uri.query, 'n=3');
    expect(errors, isEmpty);
  });

  test('a new next item after a repeat change is prefetched', () async {
    await handler.setItems(yt(2));
    await handler.skipToNext();
    await handler.setRepeatMode(AudioServiceRepeatMode.all);
    await pumpEventQueue();
    expect(backend.extracted, ['fake-1', 'fake-2', 'fake-1']);
  });

  test('nothing to prefetch: last item, same item, non-YouTube', () async {
    await handler.setItems(yt(1));
    await handler.setRepeatMode(AudioServiceRepeatMode.all);
    await handler.addItems(const []);
    await pumpEventQueue();
    expect(backend.extracted, ['fake-1']);
    const ep = Episode(guid: 'g', feedUrl: 'f', title: 'E', audioUrl: 'a');
    await handler.addItems(const [EpisodeItem(ep)]);
    await pumpEventQueue();
    expect(backend.extracted, ['fake-1']);
  });

  group('SourceResolver cache', () {
    late DateTime now;
    late SourceResolver resolver;

    setUp(() {
      now = DateTime(2026, 10, 16, 12);
      resolver = SourceResolver(
        backend,
        (t) => Uri.file(t.path),
        now: () => now,
      );
    });

    YoutubeItem item(int i) => YoutubeItem(backend.tracks[i]);

    test('a fresh prefetch is used once, then extracted anew', () async {
      resolver.prefetch(item(0));
      expect((await resolver.resolve(item(0))).uri.query, 'n=1');
      expect((await resolver.resolve(item(0))).uri.query, 'n=2');
    });

    test('a prefetch older than the ttl is not used', () async {
      resolver.prefetch(item(0));
      now = now.add(resolver.ttl + const Duration(seconds: 1));
      expect((await resolver.resolve(item(0))).uri.query, 'n=2');
    });

    test('fresh: true bypasses the cache', () async {
      resolver
        ..prefetch(item(0))
        ..prefetch(item(0));
      expect(backend.extracted, ['fake-1']);
      expect((await resolver.resolve(item(0), fresh: true)).uri.query, 'n=2');
    });

    test(
      'an in-flight prefetch is joined, a failed one re-extracted',
      () async {
        final gated = _Gated();
        final r = SourceResolver(gated, (t) => Uri.file(t.path));
        final ok = YoutubeItem(gated.tracks[0]);
        final first = gated.gate!;
        r.prefetch(ok);
        final joined = r.resolve(ok);
        first.complete();
        expect((await joined).uri.query, 'n=1');
        expect(gated.extracted, ['fake-1']);
        final wait = gated.gate = Completer<void>();
        r.prefetch(ok);
        final retried = r.resolve(ok);
        wait.completeError(Exception('flaky'));
        expect((await retried).uri.query, 'n=3');
      },
    );

    test('only the newest prefetches are kept', () async {
      resolver
        ..prefetch(item(0))
        ..prefetch(item(1))
        ..prefetch(item(2));
      await pumpEventQueue();
      expect((await resolver.resolve(item(0))).uri.query, 'n=4');
      expect((await resolver.resolve(item(2))).uri.query, 'n=3');
    });
  });
}

/// Holds the next extraction until [gate] completes (or fails).
class _Gated extends ScriptedBackend {
  Completer<void>? gate = Completer<void>();

  @override
  Future<StreamInfo> extractAudio(String videoId) async {
    final wait = gate;
    gate = null;
    final info = await super.extractAudio(videoId);
    if (wait != null) await wait.future;
    return info;
  }
}
