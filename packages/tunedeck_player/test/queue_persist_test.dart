import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

/// A store whose saves can fail or hang.
class _FlakyStore extends MemoryQueueStore {
  Object? failNext;
  Completer<void>? gate;

  @override
  Future<void> save(QueueSnapshot snapshot) async {
    final fail = failNext;
    failNext = null;
    if (fail != null) throw fail;
    await gate?.future;
    await super.save(snapshot);
  }
}

void main() {
  late ScriptedBackend backend;
  late FakeEngine engine;
  late _FlakyStore store;
  late TunedeckAudioHandler handler;

  List<QueueItem> yt(int n) => [
    for (final t in backend.tracks.take(n)) YoutubeItem(t),
  ];
  List<String> titles(QueueSnapshot s) => [for (final i in s.items) i.title];

  setUp(() {
    backend = ScriptedBackend();
    engine = FakeEngine();
    store = _FlakyStore();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
      random: Random(4),
      store: store,
      saveDelay: Duration.zero,
    );
  });

  tearDown(() => handler.dispose());

  test('nothing is saved before a queue is set', () async {
    // just_audio replays `playing == false` to a new listener at startup;
    // saving then would overwrite the stored queue with an empty one.
    await engine.pause();
    await pumpEventQueue();
    expect(store.saves, isEmpty);
  });

  test('queue changes are saved (debounced) in play order', () async {
    await handler.setItems(yt(3), start: 1, radioTag: 'ignored');
    await handler.insertNext([YoutubeItem(backend.tracks[4])]);
    await pumpEventQueue();
    final s = store.saves.last;
    expect(titles(s), [
      for (final i in [0, 1, 4, 2]) backend.tracks[i].title,
    ]);
    expect(s.index, 1);
    expect(s.radioTag, isNull); // no extender: no radio
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    await handler.moveItem(3, 0);
    await pumpEventQueue();
    expect(titles(store.saves.last).first, handler.entries.first.item.title);
    expect(store.saves.last.index, 1);
  });

  test('edits are debounced; a pause saves the playhead now', () async {
    final eng = FakeEngine();
    final st = MemoryQueueStore();
    final slow = TunedeckAudioHandler(
      backend,
      eng,
      localUrlFor: (t) => Uri.file(t.path),
      store: st,
      saveDelay: const Duration(hours: 1),
    );
    addTearDown(slow.dispose);
    await slow.setItems(yt(2), extender: (_) async => [], radioTag: 'RD');
    await slow.moveItem(1, 0);
    await pumpEventQueue();
    expect(st.saves, isEmpty);
    eng.position = const Duration(seconds: 42);
    await slow.pause();
    await pumpEventQueue();
    expect(st.saves, hasLength(1));
    final s = st.saves.last;
    expect(s.position, const Duration(seconds: 42));
    expect(s.radioTag, 'RD');
    expect(s.index, 1);
  });

  test('a failing save is logged and the next one still lands', () async {
    store.failNext = Exception('disk full');
    await handler.setItems(yt(2));
    await pumpEventQueue();
    expect(store.saves, isEmpty);
    await handler.skipToNext();
    await pumpEventQueue();
    expect(store.saves.last.index, 1);
  });

  test('saves are written one at a time, newest last', () async {
    store.gate = Completer();
    await handler.setItems(yt(2));
    await pumpEventQueue();
    await handler.skipToNext();
    await pumpEventQueue();
    store.gate!.complete();
    await pumpEventQueue();
    expect([for (final s in store.saves) s.index], [0, 1]);
  });

  test('restore loads paused at index / position, radio kept', () async {
    final snap = QueueSnapshot(
      items: yt(3),
      index: 2,
      position: const Duration(seconds: 70),
      radioTag: 'RD9',
    );
    final asked = <String>[];
    await handler.restore(
      snap,
      extender: (last) async {
        asked.add(last.title);
        return [];
      },
    );
    expect(handler.currentItem!.title, backend.tracks[2].title);
    expect(engine.playing, isFalse);
    expect(engine.sources.last.at, const Duration(seconds: 70));
    expect(engine.seeks, isEmpty);
    expect(handler.radioActive, isTrue);
    expect(handler.radioTag, 'RD9');
    expect(asked, [backend.tracks[2].title]);
    await pumpEventQueue();
    expect(store.saves.last.position, const Duration(seconds: 70));
  });

  test('restore without an extender drops the radio tag', () async {
    await handler.restore(
      QueueSnapshot(items: yt(2), index: 9, position: Duration.zero),
    );
    expect(handler.currentItem!.title, backend.tracks[1].title); // clamped
    expect(engine.seeks, isEmpty);
    await handler.restore(
      const QueueSnapshot(items: [], index: 0, position: Duration.zero),
    );
    expect(handler.currentItem, isNull);
    expect(handler.radioTag, isNull);
  });

  test('the playhead of a still-loading item is saved as zero', () async {
    await handler.setItems(yt(3));
    engine.position = const Duration(seconds: 30);
    backend.extractGate = Completer<void>().future;
    unawaited(handler.skipToQueueItem(2));
    await pumpEventQueue();
    expect(handler.resolving, isTrue);
    expect(store.saves.last.position, Duration.zero);
  });
}
