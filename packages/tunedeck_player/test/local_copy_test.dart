import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

const _ep = Episode(
  guid: 'g',
  feedUrl: 'f',
  title: 'Ep',
  audioUrl: 'https://x.invalid/ep.mp3',
);

void main() {
  late ScriptedBackend backend;
  late FakeEngine engine;
  late TunedeckAudioHandler handler;
  final copies = <String, LocalTrack>{};

  setUp(() {
    copies.clear();
    backend = ScriptedBackend();
    engine = FakeEngine();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
      localCopyFor: (item) async => copies[item.id],
    );
  });

  tearDown(() => handler.dispose());

  test('a downloaded YouTube track plays from its file, no extract', () async {
    final track = backend.tracks.first;
    copies['yt:${track.videoId}'] = LocalTrack(
      path: '/m/${track.videoId}.m4a',
      title: track.title,
      source: TrackSource.youtube,
      videoId: track.videoId,
    );
    await handler.setItems([
      YoutubeItem(track),
      YoutubeItem(backend.tracks[1]),
    ]);
    expect(engine.sources.single.uri, Uri.file('/m/fake-1.m4a'));
    expect(backend.extracted, isEmpty);
    expect(
      handler.resolvedUri(handler.currentItem!),
      Uri.file('/m/fake-1.m4a'),
    );
    await handler.skipToNext();
    expect(backend.extracted, ['fake-2']);
    expect(handler.resolvedUri(handler.currentItem!)?.scheme, 'https');
  });

  test('a downloaded episode plays from its file', () async {
    copies['rss:g'] = const LocalTrack(
      path: '/m/ep.mp3',
      title: 'Ep',
      source: TrackSource.rss,
      guid: 'g',
    );
    await handler.setItems([const EpisodeItem(_ep)]);
    expect(engine.sources.single.uri, Uri.file('/m/ep.mp3'));
  });

  test('offline history failures stay quiet', () async {
    backend.historyFailures.add(
      const BackendException(ErrorCode.network, 'offline'),
    );
    final eng = FakeEngine();
    final h = TunedeckAudioHandler(
      backend,
      eng,
      localUrlFor: (t) => Uri.file(t.path),
      historyThreshold: Duration.zero,
    );
    addTearDown(h.dispose);
    final quiet = <PlayerError>[];
    final sub = h.errors.listen(quiet.add);
    addTearDown(sub.cancel);
    await h.setItems([YoutubeItem(backend.tracks.first)]);
    eng
      ..emitPosition(const Duration(seconds: 1))
      ..emitPosition(const Duration(seconds: 2));
    await Future<void>.delayed(Duration.zero);
    expect(backend.historyFailures, isEmpty);
    expect(quiet, isEmpty);
  });

  test(
    'prefetch skips downloaded items; a failing lookup still prefetches',
    () async {
      final t = backend.tracks.first;
      final has = SourceResolver(
        backend,
        (t) => Uri.file(t.path),
        localCopyFor: (_) async => const LocalTrack(
          path: '/m/x.m4a',
          title: 'x',
          source: TrackSource.youtube,
        ),
      )..prefetch(YoutubeItem(t));
      await pumpEventQueue();
      expect(backend.extracted, isEmpty);
      expect((await has.resolve(YoutubeItem(t))).uri, Uri.file('/m/x.m4a'));
      SourceResolver(
        backend,
        (t) => Uri.file(t.path),
        localCopyFor: (_) async => throw StateError('index broken'),
      ).prefetch(YoutubeItem(t));
      await pumpEventQueue();
      expect(backend.extracted, [t.videoId]);
    },
  );
}
