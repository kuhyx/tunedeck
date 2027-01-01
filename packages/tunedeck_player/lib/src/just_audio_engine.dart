/// The production [AudioEngine], backed by just_audio.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:just_audio/just_audio.dart';
import 'package:tunedeck_player/src/audio_engine.dart';
import 'package:tunedeck_player/src/session_interruptions.dart';

EngineState _map(ProcessingState s) => switch (s) {
  ProcessingState.idle => EngineState.idle,
  ProcessingState.loading => EngineState.loading,
  ProcessingState.buffering => EngineState.buffering,
  ProcessingState.ready => EngineState.ready,
  ProcessingState.completed => EngineState.completed,
};

/// A paused player that is already opening (or has opened) a source.
typedef _Prepared = ({AudioPlayer player, Future<Duration?> loaded});

/// Adapter over just_audio. Besides the playing [AudioPlayer] it keeps a
/// *prepared* one (the next stream, opened and buffered while paused):
/// [setSource] of such a URI swaps the prepared player in instead of opening
/// the network connection, parsing the header and filling the buffer then.
class JustAudioEngine implements AudioEngine {
  /// Wraps [player], or a new one that sends headers natively.
  ///
  /// `useProxyForRequestHeaders: false` makes ExoPlayer send yt-dlp's headers
  /// itself, so Android needs no cleartext-to-localhost exception. Web cannot
  /// send custom headers at all; YouTube is hidden there (desktop host).
  /// [newPlayer] builds the prepared one (tests inject their own).
  /// `interruptions` default to the app's audio session; just_audio's own
  /// interruption handling is off, the handler reacts to them instead.
  /// [freshPlayers] opens every source after the first on a new player:
  /// just_audio_web (0.4.16) caches a player's first playlist by its id, which
  /// never changes, so a reused player would play its first source for ever.
  new({
    AudioPlayer? player,
    AudioPlayer Function(AudioLoadConfiguration load)? newPlayer,
    this._interruptions,
    this.freshPlayers = kIsWeb,
  }) : _newPlayer = newPlayer ?? _fastPlayer,
       _player = player ?? (newPlayer ?? _fastPlayer)(wholeSong) {
    _bind();
  }

  /// Prepared players kept at once (each holds a decoder and a buffer).
  static const int maxPrepared = 1;

  /// Buffering of what plays now or next: a song is loaded in one go, a long
  /// episode in blocks of about 9 minutes, so that the phone's radio can sleep
  /// in between (each packet keeps it on for some 10 s; topping up 30 s at a
  /// time kept it on for as long as music played).
  static const AudioLoadConfiguration wholeSong = AudioLoadConfiguration(
    androidLoadControl: AndroidLoadControl(
      minBufferDuration: _reserve,
      maxBufferDuration: Duration(minutes: 10),
      bufferForPlaybackDuration: _start,
      bufferForPlaybackAfterRebufferDuration: _restart,
    ),
  );

  /// More is loaded once only this much is left.
  static const Duration _reserve = Duration(seconds: 30);

  /// Start-up first: ExoPlayer starts after this much audio instead of its
  /// 2.5 s default; a stall still refills [_restart] before resuming.
  static const Duration _start = Duration(milliseconds: 250);
  static const Duration _restart = Duration(seconds: 3);

  static AudioPlayer _fastPlayer(AudioLoadConfiguration load) => AudioPlayer(
    handleInterruptions: false,
    useProxyForRequestHeaders: false,
    audioLoadConfiguration: load,
  );

  final AudioPlayer Function(AudioLoadConfiguration load) _newPlayer;

  /// Whether a player opens one source only (see the constructor).
  final bool freshPlayers;
  Stream<Interruption>? _interruptions;
  AudioPlayer _player;
  List<StreamSubscription<Object?>> _subs = const [];
  double _volume = 1;
  final Map<String, _Prepared> _prepared = {};

  /// Bumped per [setSource]: an older one still waiting for its prepared
  /// player must not take the player back from the newer source.
  int _opening = 0;

  // First listener gets the current value, as just_audio's own streams do.
  late final StreamController<EngineState> _state = StreamController.broadcast(
    sync: true,
    onListen: () => _state.add(_map(_player.processingState)),
  );
  late final StreamController<bool> _playing = StreamController.broadcast(
    sync: true,
    onListen: () => _playing.add(_player.playing),
  );
  final _position = StreamController<Duration>.broadcast(sync: true);
  final _errors = StreamController<Object>.broadcast(sync: true);

  void _bind() {
    final p = _player;
    _subs = [
      p.processingStateStream.map(_map).listen(_state.add),
      p.playingStream.listen(_playing.add),
      p.positionStream.listen(_position.add),
      p.errorStream.listen(_errors.add),
    ];
  }

  Future<void> _unbind() {
    final subs = _subs;
    _subs = const [];
    return Future.wait([for (final s in subs) s.cancel()]);
  }

  @override
  Stream<EngineState> get stateStream => _state.stream;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<Object> get errorStream => _errors.stream;

  @override
  Stream<Interruption> get interruptions =>
      _interruptions ??= sessionInterruptions();

  @override
  Duration get position => _player.position;

  @override
  bool get playing => _player.playing;

  static AudioSource _source(Uri uri, Map<String, String> headers) =>
      AudioSource.uri(uri, headers: headers.isEmpty ? null : headers);

  @override
  void preload(Uri uri, {Map<String, String> headers = const {}}) {
    final key = '$uri';
    if (_prepared.containsKey(key)) return;
    final player = _newPlayer(wholeSong);
    final loaded = player.setAudioSource(_source(uri, headers));
    _prepared[key] = (player: player, loaded: loaded);
    while (_prepared.length > maxPrepared) {
      unawaited(_prepared.remove(_prepared.keys.first)!.player.dispose());
    }
    unawaited(
      loaded.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_prepared[key]?.loaded, loaded)) _prepared.remove(key);
          unawaited(player.dispose());
        },
      ),
    );
  }

  @override
  Future<Duration?> setSource(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration? at,
  }) async {
    final opening = ++_opening;
    if (_prepared.remove('$uri') case final _Prepared prepared) {
      try {
        final length = await prepared.loaded;
        // Still paused: moving its playhead first is silent.
        if (at != null) await prepared.player.seek(at);
        if (opening != _opening) {
          unawaited(prepared.player.dispose());
          return null;
        }
        await _swapTo(prepared.player);
        return length;
      } on Object {
        // The prepared copy failed after all: open it the normal way,
        // unless another source was asked for meanwhile.
        if (opening != _opening) return null;
      }
    }
    if (freshPlayers && _player.audioSources.isNotEmpty) {
      await _swapTo(_newPlayer(wholeSong));
      if (opening != _opening) return null;
    }
    return await _player.setAudioSource(
      _source(uri, headers),
      initialPosition: at,
    );
  }

  Future<void> _swapTo(AudioPlayer next) async {
    // No await before the switch: a source opened meanwhile would land on the
    // outgoing player.
    final old = _player;
    unawaited(_unbind());
    _player = next;
    _bind();
    unawaited(old.dispose());
    if (_volume != 1) await next.setVolume(_volume);
  }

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
  Future<void> setVolume(double volume) {
    _volume = volume;
    return _player.setVolume(volume);
  }

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() async {
    await _unbind();
    for (final p in _prepared.values) {
      unawaited(p.player.dispose());
    }
    _prepared.clear();
    await _player.dispose();
    await Future.wait([
      _state.close(),
      _playing.close(),
      _position.close(),
      _errors.close(),
    ]);
  }
}
