import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

QueueItem song(String id) => LocalItem(
  LocalTrack(path: '/m/$id.m4a', title: id, source: TrackSource.local),
);

List<QueueItem> songs(int from, int to) => [
  for (var i = from; i < to; i++) song('s$i'),
];

void main() {
  late FakeEngine engine;
  late TunedeckAudioHandler handler;
  late List<String> asked;
  late List<Completer<List<QueueItem>>> pending;

  List<String> upNext() => [for (final e in handler.entries) e.item.title];

  Future<List<QueueItem>> extender(QueueItem last) {
    asked.add(last.title);
    final c = Completer<List<QueueItem>>();
    pending.add(c);
    return c.future;
  }

  setUp(() {
    engine = FakeEngine();
    asked = [];
    pending = [];
    handler = TunedeckAudioHandler(
      ScriptedBackend(),
      engine,
      localUrlFor: (t) => Uri.file(t.path),
    );
  });

  tearDown(() => handler.dispose());

  test('extends once when 3 or fewer remain, with the last item', () async {
    await handler.setItems(songs(0, 6), extender: extender, radioTag: 'RD1');
    expect(handler.radioActive, isTrue);
    expect(handler.radioTag, 'RD1');
    expect(asked, isEmpty); // 5 remain
    await handler.skipToNext(); // 4 remain
    expect(asked, isEmpty);
    await handler.skipToNext(); // 3 remain
    expect(asked, ['s5']);
    await handler.skipToNext(); // in flight: no second call
    expect(asked, ['s5']);
    pending.single.complete([song('s1'), song('s6'), song('s6'), song('s7')]);
    await pumpEventQueue();
    // Already-queued and duplicate tracks are dropped.
    expect(upNext().sublist(6), ['s6', 's7']);
    await handler.skipToNext();
    expect(asked, ['s5', 's7']);
  });

  test('turning shuffle off can bring the end near: extends', () async {
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    await handler.setItems(songs(0, 8), start: 5, extender: extender);
    expect(asked, isEmpty); // shuffled: 7 follow
    await handler.setShuffleMode(AudioServiceShuffleMode.none);
    expect(asked, ['s7']); // natural order: 2 follow
  });

  test('a download of a queued video counts as queued', () async {
    const local = LocalItem(
      LocalTrack(
        path: '/m/v1.m4a',
        title: 'v1',
        source: TrackSource.youtube,
        videoId: 'v1',
      ),
    );
    await handler.setItems([local], extender: extender);
    pending.single.complete([
      const YoutubeItem(Track(videoId: 'v1', title: 'v1')),
      const YoutubeItem(Track(videoId: 'v2', title: 'v2')),
    ]);
    await pumpEventQueue();
    expect(upNext(), ['v1', 'v2']);
  });

  test('an extender error is swallowed and retried later', () async {
    await handler.setItems(songs(0, 2), extender: extender);
    expect(asked, ['s1']);
    pending.single.completeError(Exception('offline'));
    await pumpEventQueue();
    expect(handler.radioActive, isTrue);
    await handler.skipToNext();
    expect(asked, ['s1', 's1']);
  });

  test('an empty answer adds nothing and retries on a transition', () async {
    await handler.setItems(songs(0, 2), extender: extender);
    pending.single.complete(const []);
    await pumpEventQueue();
    expect(handler.items, hasLength(2));
    await handler.skipToNext();
    expect(asked, hasLength(2));
  });

  test('edits keep the extender; replacing the queue ends it', () async {
    final states = <bool>[];
    handler.radioActiveStream.listen(states.add);
    await handler.setItems(songs(0, 8), extender: extender, radioTag: 'RD');
    await handler.insertNext([song('x')]);
    await handler.addItems([song('y')]);
    await handler.moveItem(1, 2);
    await handler.removeAt(9);
    expect(handler.radioActive, isTrue);
    for (var i = 0; i < 7; i++) {
      await handler.removeAt(1);
    }
    expect(asked, isNotEmpty); // removals count as transitions
    await handler.setItems(songs(0, 2));
    expect(handler.radioActive, isFalse);
    expect(handler.radioTag, isNull);
    pending.first.complete([song('late')]);
    await pumpEventQueue();
    expect(upNext(), ['s0', 's1']); // a stale answer is dropped
    await pumpEventQueue();
    expect(states, [true, false]);
  });

  test('a new radio is extended even while the old call hangs', () async {
    await handler.setItems(songs(0, 2), extender: extender);
    await handler.setItems(songs(10, 12), extender: extender);
    expect(asked, ['s1', 's11']);
    pending.last.complete([song('s12')]);
    await pumpEventQueue();
    expect(upNext(), ['s10', 's11', 's12']);
    pending.first.complete([song('old')]);
    await pumpEventQueue();
    expect(upNext(), hasLength(3));
  });

  test('addItems on an emptied radio queue keeps the radio', () async {
    await handler.setItems(songs(0, 1), extender: extender);
    await handler.removeAt(0);
    expect(handler.radioActive, isTrue);
    await handler.addItems([song('z')]);
    expect(handler.currentItem!.title, 'z');
    expect(handler.radioActive, isTrue);
  });
}
