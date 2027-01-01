import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/fake_just_audio.dart';

/// Web: just_audio_web keeps playing a player's first source whatever is
/// opened on it later, so each source gets a player of its own.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeJustAudioPlatform platform;

  AudioPlayer make([AudioLoadConfiguration? load]) => AudioPlayer(
    audioLoadConfiguration: load,
    handleInterruptions: false,
    handleAudioSessionActivation: false,
    useProxyForRequestHeaders: false,
  );

  JustAudioEngine build({required bool fresh}) {
    final engine = JustAudioEngine(newPlayer: make, freshPlayers: fresh);
    addTearDown(engine.dispose);
    return engine;
  }

  Uri uri(String name) => Uri.parse('https://rr.invalid/$name');

  List<List<String>> loads() => [
    for (final p in platform.players)
      if (p.loads.isNotEmpty) p.loads,
  ];

  setUp(() {
    platform = FakeJustAudioPlatform();
    JustAudioPlatform.instance = platform;
  });

  test('every source opens on its own player, the old one is gone', () async {
    final engine = build(fresh: true);
    await engine.setSource(uri('a'));
    await engine.setVolume(0.5);
    final first = platform.players.firstWhere((p) => p.loads.isNotEmpty);
    await engine.setSource(uri('b'), at: const Duration(seconds: 9));
    await pumpEventQueue();
    expect(loads(), [
      [contains('rr.invalid/a')],
      [contains('rr.invalid/b')],
    ]);
    expect(
      first.calls.contains('dispose') ||
          platform.disposedIds.contains(first.id),
      isTrue,
    );
    final second = platform.players.lastWhere((p) => p.loads.isNotEmpty);
    expect(second.calls, contains('volume 0.5'));
  });

  test('a newer source wins while the volume is carried over', () async {
    final engine = build(fresh: true);
    await engine.setSource(uri('a'));
    await engine.setVolume(0.5);
    final older = engine.setSource(uri('b'));
    final newer = engine.setSource(uri('c'));
    expect(await older, isNull);
    expect(await newer, const Duration(minutes: 2));
    expect(loads().last.single, contains('rr.invalid/c'));
  });

  test('elsewhere one player opens them all', () async {
    final engine = build(fresh: false);
    await engine.setSource(uri('a'));
    await engine.setSource(uri('b'));
    expect(loads().single, hasLength(2));
  });
}
