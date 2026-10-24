import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

void main() {
  late ScriptedBackend backend;
  late FakeEngine engine;
  late TunedeckAudioHandler handler;

  List<QueueItem> three() => [
    for (final t in backend.tracks.take(3)) YoutubeItem(t),
  ];
  int? idx() => handler.playbackState.value.queueIndex;

  setUp(() {
    backend = ScriptedBackend();
    engine = FakeEngine();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
      random: Random(1),
    );
  });

  tearDown(() async {
    await handler.dispose();
    expect(engine.disposed, isTrue);
  });

  test('next / previous walk the queue, previous restarts late', () async {
    await handler.setItems(three());
    expect(handler.queue.value, hasLength(3));
    await handler.skipToNext();
    expect(idx(), 1);
    await handler.skipToPrevious();
    expect(idx(), 0);
    await handler.skipToPrevious(); // at start: restart
    expect(engine.seeks.last, Duration.zero);
    await handler.skipToNext();
    engine.position = const Duration(seconds: 10);
    await handler.skipToPrevious();
    expect(idx(), 1);
    expect(engine.seeks.last, Duration.zero);
  });

  test('next at the end is a no-op unless repeat all', () async {
    await handler.setItems(three(), start: 2);
    await handler.skipToNext();
    expect(idx(), 2);
    await handler.setRepeatMode(AudioServiceRepeatMode.all);
    await handler.skipToNext();
    expect(idx(), 0);
    await handler.skipToPrevious();
    expect(idx(), 2);
  });

  test('completion advances, stops at end, repeat one replays', () async {
    await handler.setItems(three(), start: 1);
    engine.emitState(EngineState.completed);
    await pumpEventQueue();
    expect(idx(), 2);
    engine.emitState(EngineState.completed);
    await pumpEventQueue();
    expect(idx(), 2);
    expect(engine.playing, isFalse);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.completed,
    );
    await handler.play(); // replay from the start after completion
    expect(engine.seeks.last, Duration.zero);
    expect(engine.playing, isTrue);
    await handler.setRepeatMode(AudioServiceRepeatMode.one);
    final sources = engine.sources.length;
    engine.emitState(EngineState.completed);
    await pumpEventQueue();
    expect(engine.sources, hasLength(sources));
    expect(engine.playing, isTrue);
  });

  test('shuffle keeps the current item and visits all once', () async {
    await handler.setItems([
      for (final t in backend.tracks) YoutubeItem(t),
    ], start: 2);
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    expect(
      handler.playbackState.value.shuffleMode,
      AudioServiceShuffleMode.all,
    );
    final seen = {idx()};
    for (var i = 0; i < 4; i++) {
      await handler.skipToNext();
      seen.add(idx());
    }
    expect(seen, {0, 1, 2, 3, 4});
    await handler.setShuffleMode(AudioServiceShuffleMode.none);
    await handler.skipToQueueItem(1);
    await handler.skipToNext();
    expect(idx(), 2);
  });

  test('play / pause / seek / ff / rewind / jump / stop', () async {
    await handler.play(); // empty queue: nothing to play
    expect(engine.playing, isFalse);
    await handler.setItems(three(), play: false);
    expect(engine.playing, isFalse);
    await handler.play();
    expect(handler.playbackState.value.playing, isTrue);
    await handler.pause();
    expect(handler.playbackState.value.playing, isFalse);
    await handler.seek(const Duration(seconds: 5));
    await handler.fastForward();
    expect(engine.position, const Duration(seconds: 10));
    await handler.rewind();
    await handler.rewind();
    expect(engine.position, Duration.zero);
    await handler.skipToQueueItem(2);
    expect(idx(), 2);
    await handler.skipToQueueItem(9);
    expect(idx(), 2);
    await handler.onTaskRemoved();
    expect(engine.stopped, isTrue);
  });

  test('fast-forward stops short of the end; rewind stops at 0', () async {
    await handler.setItems(three());
    final end = engine.length; // FakeEngine: every source is 3 min
    engine.position = end - const Duration(seconds: 2);
    await handler.fastForward();
    expect(engine.seeks.last, lessThan(end));
    expect(engine.seeks.last, greaterThanOrEqualTo(end - fastForwardMargin));
    // Already inside the margin: it never moves backwards.
    final late = end - const Duration(milliseconds: 100);
    engine.position = late;
    await handler.fastForward();
    expect(engine.position, late);
    expect(idx(), 0); // the item finishes through natural completion
    engine.position = const Duration(seconds: 2);
    await handler.rewind();
    expect(engine.seeks.last, Duration.zero);
  });

  test('a seek to or past the end lands the margin short of it', () async {
    // The notification seek bar and the artwork gestures both seek through
    // here: the item must still finish through the engine's own completion.
    await handler.setItems(three());
    final end = engine.length;
    await handler.seek(end);
    expect(engine.seeks.last, end - fastForwardMargin);
    await handler.seek(end + const Duration(seconds: 10));
    expect(engine.seeks.last, end - fastForwardMargin);
    await handler.seek(end - const Duration(seconds: 1));
    expect(engine.seeks.last, end - const Duration(seconds: 1));
    expect(idx(), 0);
  });

  test(
    'fast-forward 14.1 s before the end steps 5 s, then stops short',
    () async {
      await handler.setItems(three());
      final end = engine.length;
      engine.position = end - const Duration(milliseconds: 14100);
      await handler.fastForward();
      expect(engine.seeks.last, end - const Duration(milliseconds: 9100));
      for (var i = 0; i < 3; i++) {
        await handler.fastForward();
      }
      expect(engine.seeks.last, end - fastForwardMargin);
    },
  );

  test('fast-forward without a known length seeks plainly', () async {
    engine.length = Duration.zero; // stands in for "length unknown"
    await handler.setItems(three());
    engine.position = const Duration(hours: 1);
    await handler.fastForward();
    expect(engine.seeks.last, const Duration(hours: 1, seconds: 5));
  });

  test('addItems appends, or starts an empty queue', () async {
    await handler.addItems(three().take(1).toList());
    expect(handler.currentItem?.title, 'Fake song 1');
    await handler.addItems(three().skip(1).toList());
    expect(handler.items, hasLength(3));
    expect(engine.sources, hasLength(1));
    await handler.skipToNext();
    expect(handler.currentItem?.title, 'Fake song 2');
    await handler.setItems([]);
    expect(engine.stopped, isTrue);
  });

  test('a stale load is dropped when the user skips mid-resolve', () async {
    final first = handler.setItems(three());
    final second = handler.skipToQueueItem(2);
    await Future.wait([first, second]);
    expect(engine.sources.single.uri.toString(), contains('fake-3'));
    expect(idx(), 2);
  });

  test('engine errors while nothing is loaded are ignored', () async {
    engine.emitError(Exception('x'));
    await pumpEventQueue();
    expect(backend.extracted, isEmpty);
  });
}
