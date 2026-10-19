import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

void main() {
  late ScriptedBackend backend;
  late TunedeckAudioHandler handler;

  setUp(() {
    // The list row says "Fake song 1" (as if auto-translated); the core's
    // StreamInfo.title is the untranslated original.
    backend = ScriptedBackend()..titles['fake-1'] = 'Original 1';
    handler = TunedeckAudioHandler(
      backend,
      FakeEngine(),
      localUrlFor: (t) => Uri.file(t.path),
    );
  });

  tearDown(() => handler.dispose());

  // The seed tracks carry a channel_id: all-of-YouTube rows.
  test('the resolved title replaces the row title everywhere', () async {
    await handler.setItems([for (final t in backend.tracks) YoutubeItem(t)]);
    await pumpEventQueue();
    expect(handler.currentItem!.title, 'Original 1');
    expect(handler.items.first.title, 'Original 1');
    expect(handler.mediaItem.value!.title, 'Original 1');
    expect(handler.queue.value.first.title, 'Original 1');
    expect(handler.items[1].title, 'Fake song 2', reason: 'not resolved yet');
  });

  test('the title stays after skipping away and back', () async {
    await handler.setItems([for (final t in backend.tracks) YoutubeItem(t)]);
    await handler.skipToNext();
    await pumpEventQueue();
    expect(handler.queue.value.first.title, 'Original 1');
    final shown = <String>[];
    final sub = handler.mediaItem.skip(1).listen((m) => shown.add(m!.title));
    await handler.skipToQueueItem(0);
    await pumpEventQueue();
    await sub.cancel();
    // Even before the second resolve answers, the original is shown.
    expect(shown.toSet(), {'Original 1'});
    expect(handler.items.first.title, 'Original 1');
    expect(handler.items.first.videoId, 'fake-1');
  });

  test('a YouTube Music row (no channel_id) keeps its clean title', () async {
    backend.titles['ytm-1'] = 'Song (Official Video)';
    backend.tracks.add(const Track(videoId: 'ytm-1', title: 'Song'));
    await handler.setItems([YoutubeItem(backend.tracks.last)]);
    await pumpEventQueue();
    expect(backend.extracted, ['ytm-1']);
    expect(handler.currentItem!.title, 'Song');
    expect(handler.mediaItem.value!.title, 'Song');
  });

  test('episodes and files keep their own titles', () async {
    const file = LocalTrack(
      path: '/m/f.m4a',
      title: 'File',
      source: TrackSource.local,
    );
    await handler.setItems([const LocalItem(file)]);
    expect(handler.currentItem!.title, 'File');
  });
}
