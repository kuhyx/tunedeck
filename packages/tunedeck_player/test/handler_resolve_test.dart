import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

void main() {
  late ScriptedBackend backend;
  late FakeEngine engine;
  late TunedeckAudioHandler handler;

  setUp(() {
    backend = ScriptedBackend();
    engine = FakeEngine();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.parse('/media?path=${t.path}'),
    );
  });

  tearDown(() => handler.dispose());

  test('YouTube item is resolved lazily and headers forwarded', () async {
    await handler.setItems([YoutubeItem(backend.tracks[0])]);
    expect(backend.extracted, ['fake-1']);
    expect(engine.sources.single.uri.toString(), contains('fake-1'));
    expect(engine.sources.single.headers, {'User-Agent': 'yt-dlp'});
    expect(engine.playing, isTrue);
    expect(handler.mediaItem.value?.title, 'Fake song 1');
  });

  test('episode and local items play their direct URLs', () async {
    const ep = Episode(
      guid: 'g',
      feedUrl: 'f',
      title: 'Ep',
      audioUrl: 'https://x.invalid/ep.mp3',
    );
    const local = LocalTrack(
      path: '/m/a.m4a',
      title: 'A',
      source: TrackSource.rss,
    );
    await handler.setItems([const EpisodeItem(ep), const LocalItem(local)]);
    expect(engine.sources.last.uri.toString(), 'https://x.invalid/ep.mp3');
    await handler.skipToNext();
    expect(engine.sources.last.uri.toString(), '/media?path=/m/a.m4a');
    expect(backend.extracted, isEmpty);
  });

  test('a load error re-resolves once, then succeeds', () async {
    engine.loadFailures.add(Exception('HTTP 403'));
    await handler.setItems([YoutubeItem(backend.tracks[0])]);
    expect(backend.extracted, ['fake-1', 'fake-1']);
    expect(engine.sources, hasLength(2));
    expect(engine.playing, isTrue);
  });

  test('a mid-play error resumes at the last position', () async {
    await handler.setItems([YoutubeItem(backend.tracks[0])]);
    engine
      ..emitPosition(const Duration(seconds: 42))
      ..emitError(Exception('expired'));
    await pumpEventQueue();
    expect(backend.extracted, ['fake-1', 'fake-1']);
    expect(engine.sources.last.at, const Duration(seconds: 42));
    expect(engine.seeks, isEmpty); // opened there, not played-then-seeked
    expect(engine.playing, isTrue);
  });

  test('a second failure is reported and does not loop', () async {
    final errors = <PlayerError>[];
    handler.errors.listen(errors.add);
    engine.loadFailures.addAll([Exception('403'), Exception('403')]);
    await handler.setItems([YoutubeItem(backend.tracks[0])]);
    await pumpEventQueue();
    expect(backend.extracted, hasLength(2));
    expect(errors, hasLength(1));
    expect(engine.stopped, isTrue);
  });

  test('extract failure skips to the next playable item', () async {
    backend.extractFailures.add(
      const BackendException(ErrorCode.extractFailed, 'nope'),
    );
    final errors = <PlayerError>[];
    handler.errors.listen(errors.add);
    await handler.setItems([
      YoutubeItem(backend.tracks[0]),
      YoutubeItem(backend.tracks[1]),
    ]);
    await pumpEventQueue();
    expect(errors.single.message, contains('nope'));
    expect(handler.playbackState.value.queueIndex, 1);
    expect(engine.sources.single.uri.toString(), contains('fake-2'));
  });

  test('a late error event from a failed load is not reported twice', () async {
    final errors = <PlayerError>[];
    handler.errors.listen(errors.add);
    engine.loadFailures.addAll([Exception('403'), Exception('403')]);
    await handler.setItems([YoutubeItem(backend.tracks[0])]);
    engine.emitError(Exception('403 (event)'));
    await pumpEventQueue();
    expect(errors, hasLength(1));
    expect(backend.extracted, hasLength(2));
  });
}
