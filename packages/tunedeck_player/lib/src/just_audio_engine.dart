/// The production [AudioEngine], backed by just_audio.
library;

import 'dart:async';

import 'package:just_audio/just_audio.dart';
import 'package:tunedeck_player/src/audio_engine.dart';

EngineState _map(ProcessingState s) => switch (s) {
  ProcessingState.idle => EngineState.idle,
  ProcessingState.loading => EngineState.loading,
  ProcessingState.buffering => EngineState.buffering,
  ProcessingState.ready => EngineState.ready,
  ProcessingState.completed => EngineState.completed,
};

/// Pass-through adapter over one [AudioPlayer].
class JustAudioEngine implements AudioEngine {
  /// Wraps [player], or a new one that sends headers natively.
  ///
  /// `useProxyForRequestHeaders: false` makes ExoPlayer send yt-dlp's headers
  /// itself, so Android needs no cleartext-to-localhost exception. Web cannot
  /// send custom headers at all; YouTube is hidden there (desktop host).
  new({AudioPlayer? player})
    : _player = player ?? AudioPlayer(useProxyForRequestHeaders: false);

  final AudioPlayer _player;

  @override
  Stream<EngineState> get stateStream =>
      _player.processingStateStream.map(_map);

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Stream<Object> get errorStream => _player.errorStream;

  @override
  Duration get position => _player.position;

  @override
  bool get playing => _player.playing;

  @override
  Future<Duration?> setSource(
    Uri uri, {
    Map<String, String> headers = const {},
  }) => _player.setAudioSource(
    AudioSource.uri(uri, headers: headers.isEmpty ? null : headers),
  );

  @override
  Future<void> play() async {
    // just_audio's play() completes only when playback pauses or ends.
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}
