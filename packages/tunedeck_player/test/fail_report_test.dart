import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show PlayerException;
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

/// Counts every `reportError`.
class _Recorder extends NoopDiagnostics {
  final List<Object> reports = [];

  @override
  void reportError(Object error, StackTrace? stack, {String where = 'app'}) =>
      reports.add(error);
}

// What just_audio hands over when ExoPlayer cannot read a stream (the
// Pixel's "(0) Source error", 2026-11-07).
PlayerException _source() => PlayerException(0, 'Source error', 0);

const _offline = BackendException(
  ErrorCode.network,
  'ERROR: [youtube] bSNNNMYmTKQ: Unable to download API page: '
  "HTTPSConnection(host='www.youtube.com', port=443): Failed to establish "
  'a new connection: [Errno 101] Network is unreachable',
);

void main() {
  late ScriptedBackend backend;
  late FakeEngine engine;
  late TunedeckAudioHandler handler;
  late _Recorder d;
  late List<PlayerError> errors;

  setUp(() {
    d = _Recorder();
    Diagnostics.instance = d;
    addTearDown(() => Diagnostics.instance = const NoopDiagnostics());
    backend = ScriptedBackend();
    engine = FakeEngine();
    handler = TunedeckAudioHandler(
      backend,
      engine,
      localUrlFor: (t) => Uri.file(t.path),
    );
    errors = [];
    handler.errors.listen(errors.add);
  });

  tearDown(() => handler.dispose());

  test('a track whose stream fails twice is skipped, not reported', () async {
    engine.loadFailures.addAll([_source(), _source()]);
    await handler.setItems([
      YoutubeItem(backend.tracks[0]),
      YoutubeItem(backend.tracks[1]),
    ]);
    await pumpEventQueue();
    expect(errors, hasLength(1));
    expect(handler.playbackState.value.queueIndex, 1);
    expect(engine.playing, isTrue);
    expect(d.reports, isEmpty);
  });

  test('source errors through the whole queue are reported once', () async {
    engine.loadFailures.addAll([_source(), _source()]);
    await handler.setItems([YoutubeItem(backend.tracks[0])]);
    await pumpEventQueue();
    expect(engine.stopped, isTrue);
    expect(d.reports, hasLength(1));
  });

  test('offline holds the track, unreported; PLAY resolves it again', () async {
    backend.extractFailures.add(_offline);
    await handler.setItems([
      YoutubeItem(backend.tracks[0]),
      YoutubeItem(backend.tracks[1]),
    ]);
    await pumpEventQueue();
    expect(errors.single.message, contains('Network is unreachable'));
    expect(handler.playbackState.value.queueIndex, 0);
    expect(engine.sources, isEmpty);
    expect(engine.playing, isFalse);
    expect(d.reports, isEmpty);

    await handler.play();
    await pumpEventQueue();
    // (fake-2 may be prefetched meanwhile; that is not a skip.)
    expect(backend.extracted.where((v) => v == 'fake-1'), hasLength(2));
    expect(engine.sources.single.uri.toString(), contains('fake-1'));
    expect(engine.playing, isTrue);
  });

  test('an unexpected extract failure is still reported (C9)', () async {
    backend.extractFailures.add(
      const BackendException(
        ErrorCode.extractFailed,
        'Sign in to confirm '
        "you're not a bot",
      ),
    );
    await handler.setItems([
      YoutubeItem(backend.tracks[0]),
      YoutubeItem(backend.tracks[1]),
    ]);
    await pumpEventQueue();
    expect(d.reports, hasLength(1));
    expect(handler.playbackState.value.queueIndex, 1);
  });
}
