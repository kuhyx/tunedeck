import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_just_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeJustAudioPlatform platform;
  late JustAudioEngine engine;

  setUp(() {
    platform = FakeJustAudioPlatform();
    JustAudioPlatform.instance = platform;
    engine = JustAudioEngine(
      player: AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
        useProxyForRequestHeaders: false,
      ),
    );
  });

  tearDown(() => engine.dispose());

  test('setSource forwards uri + headers and returns the length', () async {
    final states = <EngineState>[];
    engine.stateStream.listen(states.add);
    final len = await engine.setSource(
      Uri.parse('https://rr.invalid/a'),
      headers: const {'User-Agent': 'yt-dlp'},
    );
    expect(len, const Duration(minutes: 2));
    final load = platform.player.loads.single;
    expect(load, contains('https://rr.invalid/a'));
    expect(load, contains('yt-dlp'));
    await pumpEventQueue();
    expect(states, contains(EngineState.ready));
  });

  test('no headers sends none', () async {
    await engine.setSource(Uri.parse('https://rr.invalid/b'));
    expect(platform.player.loads.single, contains('headers: null'));
  });

  test('play / pause / seek / stop pass through', () async {
    final playing = <bool>[];
    engine.playingStream.listen(playing.add);
    await engine.setSource(Uri.parse('https://rr.invalid/c'));
    await engine.play();
    await pumpEventQueue();
    expect(engine.playing, isTrue);
    await engine.seek(const Duration(seconds: 4));
    await engine.pause();
    expect(engine.playing, isFalse);
    expect(playing, containsAllInOrder([true, false]));
    expect(platform.player.calls, containsAllInOrder(['play', 'seek 4']));
    expect(engine.position.inSeconds, 4);
    await engine.setVolume(0);
    expect(platform.player.calls, contains('volume 0.0'));
    await engine.stop();
  });

  test('load failures throw; mid-play errors arrive on errorStream', () async {
    final errors = <Object>[];
    engine.errorStream.listen(errors.add);
    engine.positionStream.listen((_) {});
    await engine.setSource(Uri.parse('https://rr.invalid/d'));
    platform.player.emit(ProcessingStateMessage.ready, errorCode: 403);
    await pumpEventQueue();
    expect(errors.single, isA<PlayerException>());
    platform.player.failNextLoad = PlayerException(403, 'forbidden', 0);
    await expectLater(
      engine.setSource(Uri.parse('https://rr.invalid/e')),
      throwsA(isA<PlayerException>()),
    );
  });

  test('maps every processing state', () async {
    final states = <EngineState>[];
    engine.stateStream.listen(states.add);
    await engine.setSource(Uri.parse('https://rr.invalid/f'));
    // idle is the initial state; emitting it mid-session detaches just_audio.
    for (final s in ProcessingStateMessage.values.skip(1)) {
      platform.player.emit(s);
      await pumpEventQueue();
    }
    expect(states.toSet(), EngineState.values.toSet());
  });

  test('setSource opens at the initial position', () async {
    const at = Duration(minutes: 5, seconds: 23);
    await engine.setSource(Uri.parse('https://rr.invalid/g'), at: at);
    expect(platform.player.initialPositions.single, at);
    expect(platform.player.calls, isNot(contains('seek 323')));
  });

  test('interruptions pass through from the injected source', () async {
    final focus = StreamController<Interruption>();
    final e = JustAudioEngine(
      player: AudioPlayer(
        handleInterruptions: false,
        handleAudioSessionActivation: false,
      ),
      interruptions: focus.stream,
    );
    addTearDown(e.dispose);
    final seen = <Interruption>[];
    e.interruptions.listen(seen.add);
    focus.add(Interruption.permanent);
    await pumpEventQueue();
    expect(seen, [Interruption.permanent]);
    await focus.close();
  });

  test('default constructor builds a player', () {
    expect(JustAudioEngine.new, returnsNormally);
  });
}
