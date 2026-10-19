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

  List<QueueItem> yt(int n) => [
    for (final t in backend.tracks.take(n)) YoutubeItem(t),
  ];
  String title() => handler.currentItem!.title;
  List<String> upNext() => [for (final e in handler.entries) e.item.title];
  int? idx() => handler.playbackState.value.queueIndex;

  setUp(() {
    backend = ScriptedBackend();
    engine = FakeEngine();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
      random: Random(5),
    );
  });

  tearDown(() => handler.dispose());

  test('insertNext plays right after the current item', () async {
    await handler.setItems(yt(3));
    await handler.insertNext(yt(5).sublist(3));
    expect(upNext(), [
      for (final i in [0, 3, 4, 1, 2]) backend.tracks[i].title,
    ]);
    await handler.skipToNext();
    expect(title(), backend.tracks[3].title);
  });

  test('insertNext with shuffle on really plays next', () async {
    await handler.setItems(yt(4));
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    await handler.insertNext([YoutubeItem(backend.tracks[4])]);
    expect(upNext()[1], backend.tracks[4].title);
    await handler.skipToNext();
    expect(title(), backend.tracks[4].title);
  });

  test('insertNext / addItems on an empty queue start playback', () async {
    await handler.insertNext(yt(1));
    expect(title(), backend.tracks[0].title);
    expect(engine.playing, isTrue);
    await handler.setItems(const []);
    expect(handler.currentItem, isNull);
    expect(idx(), isNull);
    await handler.addItems(yt(2));
    expect(title(), backend.tracks[0].title);
  });

  test('clearing a shuffled queue leaves nothing current', () async {
    await handler.setItems(yt(2));
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    await handler.setItems(const []);
    expect(handler.currentItem, isNull);
    expect(handler.entries, isEmpty);
    expect(idx(), isNull);
    await handler.insertNext(const []);
    expect(handler.currentItem, isNull);
  });

  test('addItems with shuffle on appends at the end of play order', () async {
    await handler.setItems(yt(3));
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    await handler.addItems([YoutubeItem(backend.tracks[4])]);
    expect(upNext().last, backend.tracks[4].title);
  });

  test('the same song twice gets two distinct entry ids', () async {
    await handler.setItems([...yt(1), ...yt(1)]);
    final ids = [for (final e in handler.entries) e.id];
    expect(ids.toSet(), hasLength(2));
    final extras = [for (final m in handler.queue.value) m.extras!['entry']];
    expect(extras, ids);
  });

  test('a retitled item keeps its entry id', () async {
    backend.titles['fake-1'] = 'Original title';
    await handler.setItems(yt(2));
    final ids = [for (final e in handler.entries) e.id];
    await pumpEventQueue();
    expect(title(), 'Original title');
    expect([for (final e in handler.entries) e.id], ids);
    expect(handler.queue.value.first.extras!['entry'], ids.first);
  });

  test('moveItem reorders what plays next, current keeps playing', () async {
    await handler.setItems(yt(4), start: 1);
    final sources = engine.sources.length;
    await handler.moveItem(3, 0);
    expect(upNext(), [
      for (final i in [3, 0, 1, 2]) backend.tracks[i].title,
    ]);
    expect(title(), backend.tracks[1].title);
    expect(idx(), 2);
    expect(engine.sources, hasLength(sources));
    await handler.moveItem(0, 0); // no-op
    await handler.moveItem(-1, 2); // out of range: ignored
    await handler.moveItem(1, 9);
    expect(title(), backend.tracks[1].title);
  });

  test('moving an item into the next slot prefetches it', () async {
    await handler.setItems(yt(4));
    await pumpEventQueue();
    expect(backend.extracted, ['fake-1', 'fake-2']);
    await handler.moveItem(3, 1);
    await pumpEventQueue();
    expect(backend.extracted, ['fake-1', 'fake-2', 'fake-4']);
    await handler.moveItem(3, 2); // upcoming unchanged: nothing new
    await pumpEventQueue();
    expect(backend.extracted, hasLength(3));
  });

  test('removing an earlier item keeps the current one playing', () async {
    await handler.setItems(yt(3), start: 2);
    final sources = engine.sources.length;
    await handler.removeAt(0);
    expect(title(), backend.tracks[2].title);
    expect(idx(), 1);
    expect(engine.sources, hasLength(sources));
    await handler.removeAt(7); // out of range
    expect(handler.items, hasLength(2));
  });

  test('removing the current item advances to the next', () async {
    await handler.setItems(yt(3));
    await handler.removeAt(0);
    expect(title(), backend.tracks[1].title);
    expect(engine.playing, isTrue);
    expect(handler.items, hasLength(2));
  });

  test('removing the current last item stops on the one before', () async {
    await handler.setItems(yt(2), start: 1);
    await handler.removeAt(1);
    expect(title(), backend.tracks[0].title);
    expect(engine.playing, isFalse);
  });

  test('removing the current last item wraps with repeat all', () async {
    await handler.setItems(yt(3), start: 2);
    await handler.setRepeatMode(AudioServiceRepeatMode.all);
    await handler.removeAt(2);
    expect(title(), backend.tracks[0].title);
    expect(engine.playing, isTrue);
  });

  test('removing the only item stops and empties the queue', () async {
    await handler.setItems(yt(1));
    await handler.removeAt(0);
    expect(handler.currentItem, isNull);
    expect(handler.queue.value, isEmpty);
    expect(handler.mediaItem.value, isNull);
    expect(engine.stopped, isTrue);
  });

  test('a removal while resolving retries the right item', () async {
    await handler.setItems(yt(3), start: 1);
    engine.loadFailures.add(Exception('HTTP 403'));
    final load = handler.skipToNext();
    await handler.removeAt(0); // shifts the loading item's index
    await load;
    expect(title(), backend.tracks[2].title);
    expect(engine.sources.last.uri.path, endsWith('fake-3.m4a'));
  });
}
