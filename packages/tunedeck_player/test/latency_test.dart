import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

void main() {
  late ScriptedBackend backend;
  late FakeEngine engine;
  late TunedeckAudioHandler handler;
  late List<Map<String, Object?>> records;
  final copies = <String, LocalTrack>{};

  List<QueueItem> yt(int n) => [
    for (final t in backend.tracks.take(n)) YoutubeItem(t),
  ];

  setUp(() {
    copies.clear();
    records = [];
    backend = ScriptedBackend();
    engine = FakeEngine();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
      localCopyFor: (item) async => copies[item.id],
      latency: records.add,
    );
  });

  tearDown(() => handler.dispose());

  /// The first advancing tick once the engine plays.
  void startSound() {
    engine.emitPosition(const Duration(milliseconds: 250));
  }

  test('a cold tap logs the extractor, then a prefetched transition', () async {
    await handler.setItems(yt(2));
    expect(records, isEmpty); // not audible yet
    engine.playing = true;
    startSound();
    expect(records.single, containsPair('source', 'innertube'));
    expect(records.single, containsPair('video_id', 'fake-1'));
    expect(records.single, containsPair('trigger', 'tap'));
    expect(records.single, containsPair('side', 'app'));
    expect(records.single['resolve_ms'], isA<int>());
    expect(records.single['play_ms'], isA<int>());
    // The second tick of the same play adds nothing.
    startSound();
    expect(records, hasLength(1));
    await pumpEventQueue();
    engine.emitState(EngineState.completed);
    await pumpEventQueue();
    startSound();
    expect(records.last, containsPair('source', 'prefetched'));
    expect(records.last, containsPair('origin', 'innertube'));
    expect(records.last, containsPair('trigger', 'auto'));
  });

  test('a downloaded track logs local, a retry logs ytdlp', () async {
    final track = backend.tracks.first;
    copies['yt:${track.videoId}'] = LocalTrack(
      path: '/m/x.m4a',
      title: 'x',
      source: TrackSource.youtube,
      videoId: track.videoId,
    );
    await handler.setItems([YoutubeItem(track)]);
    engine.playing = true;
    startSound();
    expect(records.single, containsPair('source', 'local'));
    copies.clear();
    engine.loadFailures.add(Exception('HTTP 403'));
    await handler.setItems([YoutubeItem(track)]);
    startSound();
    expect(records.last, containsPair('trigger', 'retry'));
    expect(records.last, containsPair('source', 'ytdlp'));
    expect(backend.extractModes.last, ExtractMode.ytdlp);
  });

  test(
    'no sound before ready, none while paused, none for a failure',
    () async {
      backend.extractFailures.add(
        const BackendException(ErrorCode.extractFailed, 'nope'),
      );
      await handler.setItems(yt(1));
      expect(records.single, containsPair('event', 'play_failed'));
      expect(records.single['error'], contains('nope'));
      records.clear();
      await handler.setItems(yt(1));
      engine.emitPosition(Duration.zero); // not advanced yet
      await handler.pause();
      startSound(); // advanced, but paused
      expect(records, isEmpty);
      await handler.play();
      startSound();
      expect(records, hasLength(1));
    },
  );

  test('play_ms is back-dated by how far the playhead advanced', () {
    var t = 0;
    final out = <Map<String, Object?>>[];
    final trace = PlayTrace(
      YoutubeItem(backend.tracks.first),
      'tap',
      out.add,
      nowMs: () => t,
    );
    t = 40;
    trace.resolved((source: 'innertube', origin: null));
    t = 90;
    trace.opened();
    t = 400;
    trace.onPosition(const Duration(milliseconds: 150), playing: true);
    expect(out.single['play_ms'], 250);
    expect(out.single['ready_ms'], 90);
    expect(out.single['resolve_ms'], 40);
  });
}
