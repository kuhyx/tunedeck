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

  AudioPlayer make([AudioLoadConfiguration? load]) => AudioPlayer(
    audioLoadConfiguration: load,
    handleInterruptions: false,
    handleAudioSessionActivation: false,
    useProxyForRequestHeaders: false,
  );

  Uri uri(String name) => Uri.parse('https://rr.invalid/$name');

  setUp(() {
    platform = FakeJustAudioPlatform();
    JustAudioPlatform.instance = platform;
    engine = JustAudioEngine(player: make(), newPlayer: make);
  });

  tearDown(() => engine.dispose());

  FakeAudioPlayerPlatform opened(String name) => platform.players.firstWhere(
    (p) => p.loads.any((l) => l.contains('rr.invalid/$name,')),
  );

  bool disposed(FakeAudioPlayerPlatform p) =>
      p.calls.contains('dispose') || platform.disposedIds.contains(p.id);

  test('a preloaded source is swapped in, not opened again', () async {
    final states = <EngineState>[];
    engine.stateStream.listen(states.add);
    await engine.setSource(uri('now')); // the playing player
    engine.preload(uri('next'), headers: const {'User-Agent': 'UA'});
    await pumpEventQueue();
    final playing = opened('now');
    final prepared = opened('next');
    expect(prepared.loads.single, contains('UA'));
    states.clear();
    final length = await engine.setSource(uri('next'));
    await pumpEventQueue();
    expect(length, const Duration(minutes: 2));
    expect(prepared.loads, hasLength(1)); // nothing was loaded again
    expect(disposed(playing), isTrue);
    expect(states, contains(EngineState.ready));
    await engine.play();
    await engine.seek(const Duration(seconds: 3));
    for (var i = 0; i < 200 && !prepared.calls.contains('play'); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(prepared.calls, containsAll(['play', 'seek 3']));
    expect(playing.calls, isNot(contains('play')));
    // Events of the new player reach the old subscribers.
    states.clear();
    prepared.emit(ProcessingStateMessage.buffering);
    await pumpEventQueue();
    expect(states, [EngineState.buffering]);
  });

  test('the volume carries over to the swapped-in player', () async {
    await engine.setSource(uri('now'));
    engine.preload(uri('next'));
    await pumpEventQueue();
    await engine.setVolume(0);
    await engine.setSource(uri('next'));
    expect(opened('next').calls, contains('volume 0.0'));
  });

  test('a preloaded source swapped in at a position seeks it first', () async {
    await engine.setSource(uri('now'));
    engine.preload(uri('next'));
    await pumpEventQueue();
    await engine.setSource(uri('next'), at: const Duration(seconds: 323));
    final prepared = opened('next');
    expect(prepared.loads, hasLength(1));
    expect(prepared.calls, contains('seek 323'));
    expect(prepared.calls, isNot(contains('play')));
  });

  test(
    'what plays is loaded whole, a row that is only a guess is not',
    () async {
      engine = JustAudioEngine(newPlayer: make);
      await engine.setSource(uri('now'));
      engine.preload(uri('next'), isNext: true);
      await pumpEventQueue();
      engine.preload(uri('row'));
      await pumpEventQueue();
      expect(platform.maxBuffers, const [
        Duration(minutes: 10),
        Duration(minutes: 10),
        Duration(minutes: 2),
      ]);
    },
  );

  test('a source that was not preloaded opens as before', () async {
    engine.preload(uri('a'));
    await pumpEventQueue();
    await engine.setSource(uri('b'));
    expect(opened('b'), isNot(same(opened('a'))));
    expect(opened('a').loads, hasLength(1));
  });

  test('a failed preload is dropped and opens the normal way', () async {
    platform.nextPlayerFailsWith = PlayerException(403, 'x', 0);
    engine.preload(uri('bad'));
    await pumpEventQueue();
    expect(disposed(platform.players.single), isTrue);
    await engine.setSource(uri('bad'));
    expect(opened('bad').loads, hasLength(1));
    expect(platform.players, hasLength(2));
  });

  for (final fails in [true, false]) {
    test('a tap during a slow open keeps the player (fails: $fails)', () async {
      await engine.setSource(uri('now'));
      final slow = Completer<void>();
      platform.nextPlayerWaitsFor = slow.future;
      if (fails) platform.nextPlayerFailsWith = PlayerException(403, 'x', 0);
      engine.preload(uri('stuck'));
      await pumpEventQueue();
      final stuck = engine.setSource(uri('stuck'));
      await engine.setSource(uri('tapped')); // the user picked another song
      slow.complete();
      expect(await stuck, isNull);
      await pumpEventQueue();
      final playing = platform.players.first;
      expect(playing.loads, hasLength(2)); // now, tapped; never "stuck"
      expect(playing.loads.last, contains('tapped'));
      expect(disposed(playing), isFalse);
      expect(disposed(platform.players.last), isTrue);
    });
  }

  test('only the newest few are kept; dispose releases them all', () async {
    for (var i = 0; i < JustAudioEngine.maxPrepared + 2; i++) {
      engine.preload(uri('p$i'));
      await pumpEventQueue();
    }
    final all = List.of(platform.players);
    expect(all.where(disposed), hasLength(2));
    await engine.dispose();
    await pumpEventQueue();
    expect(all.every(disposed), isTrue);
    engine = JustAudioEngine(player: make(), newPlayer: make);
  });
}
