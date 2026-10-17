import 'package:audio_service/audio_service.dart' hide Rating;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_engine.dart';
import 'support/scripted_backend.dart';

Future<TunedeckAudioHandler> fakeInit({
  required TunedeckAudioHandler Function() builder,
  AudioServiceConfig? config,
}) async {
  expect(config?.androidNotificationChannelId, 'com.kuhy.tunedeck.playback');
  return builder();
}

Future<void> noSession() async {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ScriptedBackend backend;
  late FakeEngine engine;
  late PlayerController c;

  setUp(() async {
    backend = ScriptedBackend();
    engine = FakeEngine();
    c = await initPlayer(
      backend,
      localUrlFor: (t) => Uri.file(t.path),
      engine: () => engine,
      init: fakeInit,
      configureSession: noSession,
    );
  });

  tearDown(() async {
    c.dispose();
    await c.handler.dispose();
  });

  test('mirrors handler state and notifies on changes', () async {
    var notes = 0;
    c.addListener(() => notes++);
    expect(c.youtubeAvailable, isTrue);
    expect(c.current, isNull);
    await c.playItems([for (final t in backend.tracks) YoutubeItem(t)]);
    expect(notes, greaterThan(0));
    expect(c.items, hasLength(5));
    expect(c.index, 0);
    expect(c.playing, isTrue);
    expect(c.busy, isFalse);
    expect(c.duration, const Duration(minutes: 3));
    engine.emitPosition(const Duration(seconds: 7));
    expect(c.position.value, const Duration(seconds: 7));
    expect(c.handler.position, const Duration(seconds: 7));
    expect(c.errors, isA<Stream<PlayerError>>());
    await c.togglePlay();
    expect(c.playing, isFalse);
    await c.togglePlay();
    await c.next();
    expect(c.index, 1);
    await c.previous();
    await c.jumpTo(3);
    expect(c.index, 3);
    await c.seek(const Duration(seconds: 1));
    await c.enqueue([YoutubeItem(backend.tracks.first)]);
    expect(c.items, hasLength(6));
  });

  test('shuffle toggles and repeat cycles off -> all -> one -> off', () async {
    await c.playItems([YoutubeItem(backend.tracks.first)]);
    await c.toggleShuffle();
    expect(c.shuffle, isTrue);
    await c.toggleShuffle();
    expect(c.shuffle, isFalse);
    final seen = <AudioServiceRepeatMode>[];
    for (var i = 0; i < 3; i++) {
      await c.cycleRepeat();
      seen.add(c.repeat);
    }
    expect(seen, [
      AudioServiceRepeatMode.all,
      AudioServiceRepeatMode.one,
      AudioServiceRepeatMode.none,
    ]);
    await c.handler.setRepeatMode(AudioServiceRepeatMode.group);
    await c.cycleRepeat();
    expect(c.repeat, AudioServiceRepeatMode.one);
  });

  test('like toggles via rate_song; failure reverts and rethrows', () async {
    await c.playItems([YoutubeItem(backend.tracks[2])]);
    expect(c.canLike, isTrue);
    expect(c.liked, isFalse);
    await c.toggleLike();
    expect(c.liked, isTrue);
    await c.toggleLike();
    expect(backend.ratings.map((r) => r.$2), [Rating.like, Rating.indifferent]);
    backend.rateFailures.add(const BackendException(ErrorCode.network, 'x'));
    await expectLater(c.toggleLike(), throwsA(isA<BackendException>()));
    expect(c.liked, isFalse);
  });

  test('like is a no-op for non-YouTube items', () async {
    const ep = Episode(guid: 'g', feedUrl: 'f', title: 'E', audioUrl: 'u');
    await c.playItems([const EpisodeItem(ep)]);
    expect(c.canLike, isFalse);
    expect(c.liked, isFalse);
    await c.toggleLike();
    expect(backend.ratings, isEmpty);
  });

  test('service stays in the foreground while paused', () {
    // Android 12+ refuses to restart a foreground service from the
    // background (ForegroundServiceStartNotAllowedException on resume).
    expect(kTunedeckAudioConfig.androidStopForegroundOnPause, isFalse);
    expect(kTunedeckAudioConfig.androidNotificationOngoing, isFalse);
  });

  test('initPlayer: youtube flag from capabilities, failure = false', () async {
    final desktop = await initPlayer(
      FakeBackend(youtubeAvailable: false),
      localUrlFor: (t) => Uri.file(t.path),
      engine: FakeEngine.new,
      init: fakeInit,
      configureSession: noSession,
    );
    expect(desktop.youtubeAvailable, isFalse);
    final broken = await initPlayer(
      _BrokenCaps(),
      localUrlFor: (t) => Uri.file(t.path),
      engine: FakeEngine.new,
      init: fakeInit,
      configureSession: noSession,
    );
    expect(broken.youtubeAvailable, isFalse);
    final forced = await initPlayer(
      _BrokenCaps(),
      localUrlFor: (t) => Uri.file(t.path),
      youtubeAvailable: true,
      engine: FakeEngine.new,
      init: fakeInit,
      configureSession: noSession,
    );
    expect(forced.youtubeAvailable, isTrue);
  });

  test('configureMusicSession configures audio_session as music', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.audio_session'),
          (call) async {
            calls.add(call);
            return null;
          },
        );
    await configureMusicSession();
    expect(calls.map((m) => m.method), contains('setConfiguration'));
  });

  test('a shown row is handed to the player for prefetch', () async {
    c.trackShown(backend.tracks[3]);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(backend.extracted, ['fake-4']);
  });
}

class _BrokenCaps extends FakeBackend {
  @override
  Future<Capabilities> capabilities() async =>
      throw const BackendException(ErrorCode.internal, 'host down');
}
