import 'dart:async';

import 'package:tunedeck_player/tunedeck_player.dart';

/// One `setSource` call as seen by the fake.
typedef SourceCall = ({Uri uri, Map<String, String> headers, Duration? at});

/// Scriptable [AudioEngine]: records calls, lets tests push events.
class FakeEngine implements AudioEngine {
  final _state = StreamController<EngineState>.broadcast(sync: true);
  final _playing = StreamController<bool>.broadcast(sync: true);
  final _pos = StreamController<Duration>.broadcast(sync: true);
  final _errors = StreamController<Object>.broadcast(sync: true);
  final _focus = StreamController<Interruption>.broadcast(sync: true);

  /// Every source set, in order.
  final List<SourceCall> sources = [];

  /// Every seek, in order.
  final List<Duration> seeks = [];

  /// Every URI the handler asked to prepare in the background.
  final List<Uri> preloads = [];

  /// Those of [preloads] that play next, so all of them may be loaded.
  final List<Uri> wholePreloads = [];

  /// Errors to throw from the next `setSource` calls, consumed in order.
  final List<Object> loadFailures = [];

  /// Every volume set, in order.
  final List<double> volumes = [];

  /// Current volume.
  double volume = 1;

  /// Whether dispose ran.
  bool disposed = false;

  /// Whether stop ran.
  bool stopped = false;

  @override
  bool playing = false;

  @override
  Duration position = Duration.zero;

  /// The length every `setSource` reports.
  Duration length = const Duration(minutes: 3);

  @override
  Stream<EngineState> get stateStream => _state.stream;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<Duration> get positionStream => _pos.stream;

  @override
  Stream<Object> get errorStream => _errors.stream;

  @override
  Stream<Interruption> get interruptions => _focus.stream;

  @override
  Future<Duration?> setSource(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration? at,
  }) async {
    sources.add((uri: uri, headers: headers, at: at));
    position = at ?? Duration.zero;
    if (loadFailures.isNotEmpty) throw loadFailures.removeAt(0);
    _state.add(EngineState.ready);
    return length;
  }

  @override
  void preload(
    Uri uri, {
    Map<String, String> headers = const {},
    bool isNext = false,
  }) {
    preloads.add(uri);
    if (isNext) wholePreloads.add(uri);
  }

  @override
  Future<void> play() async {
    playing = true;
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    playing = false;
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    this.position = position;
  }

  @override
  Future<void> setVolume(double volume) async {
    volumes.add(volume);
    this.volume = volume;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    playing = false;
    _playing.add(false);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await Future.wait([
      _state.close(),
      _playing.close(),
      _pos.close(),
      _errors.close(),
      _focus.close(),
    ]);
  }

  /// Pushes a processing state.
  void emitState(EngineState s) => _state.add(s);

  /// Moves the playhead and broadcasts it.
  void emitPosition(Duration p) {
    position = p;
    _pos.add(p);
  }

  /// Simulates a mid-playback failure.
  void emitError(Object e) => _errors.add(e);

  /// Simulates an audio-focus change or a headphone unplug.
  void interrupt(Interruption i) => _focus.add(i);
}
