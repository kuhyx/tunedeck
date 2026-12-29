/// The thin playback seam the handler drives, so tests can fake the player.
library;

/// Processing state of the underlying player.
enum EngineState {
  /// Nothing loaded.
  idle,

  /// Opening a source.
  loading,

  /// Waiting for data.
  buffering,

  /// Able to play.
  ready,

  /// Reached the end of the source.
  completed,
}

/// The system taking audio away from tunedeck (or giving it back).
enum Interruption {
  /// Another app needs audio for a while (a call, a navigation prompt):
  /// pause, and resume once it [ended].
  transient,

  /// Another player took audio for good: pause and stay paused.
  permanent,

  /// A [transient] interruption is over.
  ended,

  /// Headphones were unplugged: pause.
  noisy,
}

/// One source at a time; the handler owns the queue, shuffle and repeat.
abstract interface class AudioEngine {
  /// Processing-state changes.
  Stream<EngineState> get stateStream;

  /// Play/pause changes.
  Stream<bool> get playingStream;

  /// Playhead updates while a source is loaded.
  Stream<Duration> get positionStream;

  /// Failures after a source loaded (e.g. an expired stream URL mid-play).
  Stream<Object> get errorStream;

  /// Audio-focus changes and headphone unplugs; the engine itself never
  /// pauses or resumes for them, the handler decides.
  Stream<Interruption> get interruptions;

  /// Current playhead.
  Duration get position;

  /// Whether playback is running.
  bool get playing;

  /// Loads [uri], sending [headers] with every request, opened [at] that
  /// playhead (no audible start from 0); returns its length.
  ///
  /// Throws when the source cannot be opened (HTTP 403, missing file, ...).
  Future<Duration?> setSource(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration? at,
  });

  /// Prepares [uri] in the background (paused) so a later [setSource] of the
  /// same [uri] opens at once. Best effort: failures are dropped.
  /// [isNext]: it plays after the current item, so all of it may be loaded.
  void preload(
    Uri uri, {
    Map<String, String> headers = const {},
    bool isNext = false,
  });

  /// Starts playback; completes once the request is issued, not at the end.
  Future<void> play();

  /// Pauses.
  Future<void> pause();

  /// Moves the playhead.
  Future<void> seek(Duration position);

  /// Sets the output volume (0 = muted, 1 = full).
  Future<void> setVolume(double volume);

  /// Stops and releases the decoder (keeps the engine usable).
  Future<void> stop();

  /// Releases everything; the engine is unusable afterwards.
  Future<void> dispose();
}
