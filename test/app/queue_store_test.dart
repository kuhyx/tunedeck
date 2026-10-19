import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/queue_store.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

void main() {
  late FakeBackend backend;

  QueueSnapshot snap({String? radioTag, int index = 1}) => QueueSnapshot(
    items: [
      YoutubeItem(backend.tracks[0]),
      const LocalItem(localTrack),
      YoutubeItem(backend.tracks[2]),
    ],
    index: index,
    position: const Duration(seconds: 7),
    radioTag: radioTag,
  );

  PlayerController player() {
    final p = fakePlayer(backend);
    addTearDown(() async {
      p.dispose();
      await p.handler.dispose();
    });
    return p;
  }

  setUp(() => backend = FakeBackend());

  test('BackendQueueStore saves JSON and loads it back', () async {
    final store = BackendQueueStore(backend);
    expect(await store.load(), isNull);
    await store.save(snap(radioTag: 'RD1'));
    expect(backend.savedQueue, snap(radioTag: 'RD1').toJson());
    final back = (await store.load())!;
    expect(back.toJson(), snap(radioTag: 'RD1').toJson());
  });

  test('BackendQueueStore.load: core failure or garbage is no queue', () async {
    final store = BackendQueueStore(backend);
    backend.savedQueue = {'items': 'nope'};
    expect(await store.load(), isNull);
    backend.savedQueue = {
      'items': [
        {'type': 'mystery'},
      ],
      'index': 0,
      'position_us': 0,
    };
    expect(await store.load(), isNull);
    backend.queueError = const BackendException(ErrorCode.internal, 'x');
    expect(await store.load(), isNull);
  });

  test('restoreSavedQueue: paused at the saved item, radio rebuilt', () async {
    final p = player();
    await BackendQueueStore(backend).save(snap(radioTag: 'RD1'));
    await restoreSavedQueue(
      p,
      backend,
      BackendQueueStore(backend),
      youtube: true,
    );
    await pumpEventQueue();
    expect(p.items.take(3).map((i) => i.id), snap().items.map((i) => i.id));
    expect(p.index, 1);
    expect(p.playing, isFalse);
    expect((p.radioActive, p.radioTag), (true, 'RD1'));
    // The rebuilt extender continues the same radio from the last item.
    expect(backend.radioCalls.last, ('fake-3', 'RD1'));
  });

  test('restoreSavedQueue: no YouTube or no tag means no radio', () async {
    var p = player();
    await BackendQueueStore(backend).save(snap(radioTag: 'RD1'));
    await restoreSavedQueue(
      p,
      backend,
      BackendQueueStore(backend),
      youtube: false,
    );
    expect((p.items.length, p.radioActive), (3, false));
    p = player();
    await BackendQueueStore(backend).save(snap());
    await restoreSavedQueue(
      p,
      backend,
      BackendQueueStore(backend),
      youtube: true,
    );
    expect((p.items.length, p.radioActive), (3, false));
    expect(backend.radioCalls, isEmpty);
  });

  test(
    'restoreSavedQueue: nothing saved (or empty) leaves the player',
    () async {
      final p = player();
      await restoreSavedQueue(
        p,
        backend,
        BackendQueueStore(backend),
        youtube: true,
      );
      expect(p.items, isEmpty);
      backend.savedQueue = const QueueSnapshot(
        items: [],
        index: 0,
        position: Duration.zero,
      ).toJson();
      await restoreSavedQueue(
        p,
        backend,
        BackendQueueStore(backend),
        youtube: true,
      );
      expect(p.items, isEmpty);
    },
  );
}
