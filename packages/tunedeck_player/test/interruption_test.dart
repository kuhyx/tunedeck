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

void main() {
  late ScriptedBackend backend;
  late FakeEngine engine;
  late MemoryQueueStore store;
  late TunedeckAudioHandler handler;
  const at = Duration(minutes: 5, seconds: 23);

  setUp(() async {
    backend = ScriptedBackend();
    engine = FakeEngine()..length = const Duration(hours: 1);
    store = MemoryQueueStore();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
      store: store,
      saveDelay: Duration.zero,
    );
    await handler.setItems([const EpisodeItem(_ep)]);
    engine.position = at;
  });

  tearDown(() => handler.dispose());

  test('a transient loss pauses and resumes when focus returns', () async {
    engine.interrupt(Interruption.transient);
    await pumpEventQueue();
    expect(engine.playing, isFalse);
    engine.interrupt(Interruption.ended);
    await pumpEventQueue();
    expect(engine.playing, isTrue);
    expect(engine.position, at);
    expect(engine.sources, hasLength(1));
  });

  test(
    'a permanent loss stays paused; PLAY resumes at the same spot',
    () async {
      engine.interrupt(Interruption.permanent);
      await pumpEventQueue();
      expect(engine.playing, isFalse);
      engine.interrupt(Interruption.ended); // never auto-resumes
      await pumpEventQueue();
      expect(engine.playing, isFalse);
      await handler.play();
      await pumpEventQueue();
      expect(engine.playing, isTrue);
      expect(engine.position, at);
      expect(engine.sources, hasLength(1)); // not reloaded
      expect(engine.seeks, isEmpty); // no jump back to 0
    },
  );

  test(
    'the interruption pause saves the queue and the item position',
    () async {
      engine.interrupt(Interruption.permanent);
      await pumpEventQueue();
      expect(store.saves.last.position, at);
      expect(backend.positions['rss:g1'], at);
    },
  );

  test('a user pause during a transient loss is not undone', () async {
    engine.interrupt(Interruption.transient);
    await handler.pause();
    engine.interrupt(Interruption.ended);
    await pumpEventQueue();
    expect(engine.playing, isFalse);
  });

  test('a transient loss while paused does not start playback', () async {
    await handler.pause();
    engine
      ..interrupt(Interruption.transient)
      ..interrupt(Interruption.ended);
    await pumpEventQueue();
    expect(engine.playing, isFalse);
  });

  test('unplugged headphones pause for good', () async {
    engine.interrupt(Interruption.noisy);
    await pumpEventQueue();
    expect(engine.playing, isFalse);
    engine.interrupt(Interruption.ended);
    await pumpEventQueue();
    expect(engine.playing, isFalse);
  });
}
