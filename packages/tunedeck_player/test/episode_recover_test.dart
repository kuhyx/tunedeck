import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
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

/// Counts every `reportError`.
class _Recorder extends NoopDiagnostics {
  final List<(Object, String)> reports = [];

  @override
  void reportError(Object error, StackTrace? stack, {String where = 'app'}) =>
      reports.add((error, where));
}

const _file = LocalTrack(
  path: '/m/a.m4a',
  title: 'A',
  source: TrackSource.local,
);

void main() {
  late ScriptedBackend backend;
  late FakeEngine engine;
  late MemoryQueueStore store;
  late TunedeckAudioHandler handler;
  late List<PlayerError> errors;
  const at = Duration(minutes: 5, seconds: 23);

  setUp(() {
    backend = ScriptedBackend();
    engine = FakeEngine()..length = const Duration(hours: 1);
    store = MemoryQueueStore();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
      store: store,
      saveDelay: const Duration(hours: 1),
    );
    errors = [];
    handler.errors.listen(errors.add);
  });

  tearDown(() => handler.dispose());

  /// Whether the next (YouTube) item was ever opened; its stream may be
  /// prefetched, that is not a skip.
  bool movedOn() => engine.sources.any((c) => '${c.uri}'.contains('fake-1'));

  Future<void> playThenFail(QueueItem item) async {
    await handler.setItems([item, YoutubeItem(backend.tracks[0])]);
    engine
      ..emitPosition(at)
      ..emitError(Exception('connection reset'));
    await pumpEventQueue();
  }

  for (final (name, item) in [
    ('episode', const EpisodeItem(_ep) as QueueItem),
    ('local file', const LocalItem(_file)),
  ]) {
    test('a $name that fails mid-play reopens the same URL there', () async {
      await playThenFail(item);
      expect(engine.sources, hasLength(2));
      expect(engine.sources.last.uri, engine.sources.first.uri);
      expect(engine.sources.last.at, at);
      expect(handler.currentItem, item);
      expect(engine.playing, isTrue);
      expect(movedOn(), isFalse);
    });
  }

  test('a failed reopen stays on the episode, paused at its spot', () async {
    engine.loadFailures.add(Exception('offline'));
    await playThenFail(const EpisodeItem(_ep));
    expect(handler.currentItem, const EpisodeItem(_ep));
    expect(movedOn(), isFalse);
    expect(engine.playing, isFalse);
    expect(engine.stopped, isFalse);
    expect(errors.single.item, const EpisodeItem(_ep));
    expect(handler.snapshot.position, at);
    expect(store.saves.last.position, at);
    expect(backend.positions['rss:g1'], at);
    // PLAY opens it again at the same spot, not at 0.
    await handler.play();
    await pumpEventQueue();
    expect(engine.sources.last.at, at);
    expect(engine.playing, isTrue);
  });

  test('an episode that cannot open at all is not skipped', () async {
    backend.positions['rss:g1'] = at;
    engine.loadFailures.addAll([Exception('offline'), Exception('offline')]);
    await handler.setItems([
      const EpisodeItem(_ep),
      YoutubeItem(backend.tracks[0]),
    ]);
    await pumpEventQueue();
    expect(engine.sources, hasLength(2));
    expect(engine.sources.last.at, at);
    expect(handler.currentItem, const EpisodeItem(_ep));
    expect(movedOn(), isFalse);
    expect(errors, hasLength(1));
    expect(handler.snapshot.position, at);
    expect(backend.positions['rss:g1'], at);
  });

  test('a playback failure is reported as a break', () async {
    final d = _Recorder();
    Diagnostics.instance = d;
    addTearDown(() => Diagnostics.instance = const NoopDiagnostics());
    engine.loadFailures.add(Exception('offline'));
    await playThenFail(const EpisodeItem(_ep));
    // The failure the user is held on: the engine's mid-play error.
    expect(d.reports.single.$2, 'player');
    expect('${d.reports.single.$1}', contains('connection reset'));
  });
}
