import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

const _blocked = BackendException(
  ErrorCode.network,
  'Cannot reach music.youtube.com: [Errno 13] Permission denied',
);

/// Every YouTube call fails as when Android blocks the app's network.
class _Blocked extends ScriptedBackend {
  @override
  Future<StreamInfo> extractAudio(
    String videoId, {
    ExtractMode mode = ExtractMode.auto,
  }) async {
    extracted.add(videoId);
    throw _blocked;
  }

  @override
  Future<List<SponsorSegment>> sponsorSegments(String videoId) async =>
      throw _blocked;

  @override
  Future<void> addHistoryItem(String videoId) async => throw _blocked;
}

void main() {
  test('a downloaded track plays with the network blocked', () async {
    final backend = _Blocked();
    final track = backend.tracks.first;
    final copy = LocalTrack(
      path: '/m/${track.videoId}.m4a',
      title: track.title,
      source: TrackSource.youtube,
      videoId: track.videoId,
    );
    final engine = FakeEngine();
    final handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
      localCopyFor: (item) async => item.id == 'yt:fake-1' ? copy : null,
      historyThreshold: Duration.zero,
    );
    addTearDown(handler.dispose);
    final errors = <PlayerError>[];
    final sub = handler.errors.listen(errors.add);
    addTearDown(sub.cancel);

    await handler.setItems([YoutubeItem(track), LocalItem(copy)]);
    engine
      ..emitPosition(const Duration(seconds: 1))
      ..emitPosition(const Duration(seconds: 2));
    await Future<void>.delayed(Duration.zero);
    expect(engine.sources.single.uri, Uri.file('/m/fake-1.m4a'));
    await handler.skipToNext();
    expect(engine.sources.last.uri, Uri.file('/m/fake-1.m4a'));
    expect(backend.extracted, isEmpty, reason: 'no network before playing');
    expect(errors, isEmpty);
  });
}
