import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

/// Plays [seconds] of audio in 500 ms ticks starting at [from].
void tick(FakeEngine e, int seconds, {int from = 0}) {
  for (var ms = from * 1000; ms <= (from + seconds) * 1000; ms += 500) {
    e.emitPosition(Duration(milliseconds: ms));
  }
}

void main() {
  group('HistoryTracker', () {
    test('counts played time, not seeks or paused ticks', () {
      final fired = <String>[];
      HistoryTracker(fired.add, threshold: const Duration(seconds: 2))
        ..start('v')
        ..onPosition(Duration.zero, playing: true)
        ..onPosition(const Duration(seconds: 60), playing: true) // seek
        ..onPosition(const Duration(seconds: 61), playing: false)
        ..onPosition(const Duration(seconds: 62), playing: true)
        ..onPosition(const Duration(seconds: 61), playing: true) // back
        ..onPosition(const Duration(seconds: 62), playing: true)
        ..onPosition(const Duration(seconds: 63), playing: true)
        ..onPosition(const Duration(seconds: 64), playing: true);
      expect(fired, ['v']);
    });

    test('ignores non-YouTube items', () {
      final fired = <String>[];
      HistoryTracker(fired.add, threshold: const Duration(seconds: 1))
        ..start(null)
        ..onPosition(Duration.zero, playing: true)
        ..onPosition(const Duration(seconds: 1), playing: true);
      expect(fired, isEmpty);
    });
  });

  group('handler history', () {
    late ScriptedBackend backend;
    late FakeEngine engine;
    late TunedeckAudioHandler handler;
    late List<PlayerError> errors;

    setUp(() async {
      backend = ScriptedBackend();
      engine = FakeEngine();
      handler = TunedeckAudioHandler(
        backend,
        engine,
        localUrlFor: (t) => Uri.file(t.path),
      );
      errors = [];
      handler.errors.listen(errors.add);
      await handler.setItems([
        YoutubeItem(backend.tracks[0]),
        YoutubeItem(backend.tracks[1]),
      ]);
    });

    tearDown(() => handler.dispose());

    test('reports once after 30 s of playback', () async {
      tick(engine, 29);
      await pumpEventQueue();
      expect(backend.history, isEmpty);
      tick(engine, 40, from: 29);
      await pumpEventQueue();
      expect(backend.history, ['fake-1']);
    });

    test('a seek past 30 s does not count', () async {
      engine
        ..emitPosition(Duration.zero)
        ..emitPosition(const Duration(seconds: 90));
      await pumpEventQueue();
      expect(backend.history, isEmpty);
    });

    test('paused time does not count', () async {
      await handler.pause();
      tick(engine, 40);
      await pumpEventQueue();
      expect(backend.history, isEmpty);
    });

    test('each new track counts separately', () async {
      tick(engine, 31);
      await handler.skipToNext();
      tick(engine, 31);
      await pumpEventQueue();
      expect(backend.history, ['fake-1', 'fake-2']);
    });

    test('not_logged_in is ignored silently', () async {
      backend.historyFailures.add(
        const BackendException(ErrorCode.notLoggedIn, 'no cookies'),
      );
      tick(engine, 31);
      await pumpEventQueue();
      expect(errors, isEmpty);
    });

    test('youtube_unavailable is ignored silently', () async {
      backend.historyFailures.add(
        const BackendException(ErrorCode.youtubeUnavailable, 'desktop'),
      );
      tick(engine, 31);
      await pumpEventQueue();
      expect(errors, isEmpty);
    });

    test('other history failures are surfaced, playback continues', () async {
      backend.historyFailures.add(
        const BackendException(ErrorCode.network, 'offline'),
      );
      tick(engine, 31);
      await pumpEventQueue();
      expect(errors.single.message, 'offline');
      expect(errors.single.toString(), contains('Fake song 1'));
      expect(engine.playing, isTrue);
    });
  });
}
