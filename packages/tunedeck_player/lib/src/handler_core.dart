part of 'audio_handler.dart';

/// Thrown by `_open` when the engine rejects a source.
class _SourceError implements Exception {
  const new(this.error);
  final Object error;
}

/// State, lazy resolve, retry and auto-advance; controls live in the
/// public subclass.
abstract class _HandlerCore extends BaseAudioHandler {
  new(
    Backend backend,
    AudioEngine engine, {
    required LocalUrlFor localUrlFor,
    LocalCopyFor? localCopyFor,
    this._latency,
    Random? random,
    Duration historyThreshold = const Duration(seconds: 30),
  }) : _backend = backend,
       _engine = engine,
       _resolver = SourceResolver(
         backend,
         localUrlFor,
         localCopyFor: localCopyFor,
         preload: (uri, headers) => engine.preload(uri, headers: headers),
       ),
       _order = PlayOrder(random: random) {
    _history = HistoryTracker(_reportHistory, threshold: historyThreshold);
    _subs = [
      _engine.stateStream.listen(_onState),
      _engine.playingStream.listen((_) => _broadcast()),
      _engine.positionStream.listen((p) {
        _history.onPosition(p, playing: _engine.playing);
        _trace?.onPosition(p, playing: _engine.playing);
      }),
      _engine.errorStream.listen(_onEngineError),
    ];
    _broadcast();
  }

  final Backend _backend;
  final AudioEngine _engine;
  final SourceResolver _resolver;
  final PlayOrder _order;
  final LatencySink? _latency;
  PlayTrace? _trace;
  late final HistoryTracker _history;
  late final List<StreamSubscription<Object?>> _subs;
  final _errors = StreamController<PlayerError>.broadcast();

  List<QueueItem> _items = [];
  int? _index;
  int _token = 0;
  bool _loading = false;
  bool _retried = false;

  /// Engine reached `ready` for the current open; earlier error events
  /// belong to a failed load that was already handled.
  bool _ready = false;
  int _failStreak = 0;
  EngineState _engineState = EngineState.idle;
  AudioServiceRepeatMode _repeat = AudioServiceRepeatMode.none;
  AudioServiceShuffleMode _shuffle = AudioServiceShuffleMode.none;

  /// The queue, in natural (unshuffled) order.
  List<QueueItem> get items => List.unmodifiable(_items);

  /// The item loaded now, if any.
  QueueItem? get currentItem => switch (_index) {
    final int i => _items[i],
    _ => null,
  };

  /// Playhead updates (in-process; finer than [playbackState]).
  Stream<Duration> get positionStream => _engine.positionStream;

  /// Current playhead.
  Duration get position => _engine.position;

  /// Whether the current item's source is still being resolved / opened; the
  /// engine's playhead then still belongs to the previous item.
  bool get resolving => _loading;

  /// Playback failures for the UI to surface.
  Stream<PlayerError> get errors => _errors.stream;

  Future<void> _load(
    int index, {
    required bool play,
    Duration? at,
    bool retry = false,
    String trigger = 'tap',
  }) async {
    final token = ++_token;
    final item = _items[index];
    final sink = _latency;
    final trace = _trace = play && sink != null
        ? PlayTrace(
            item,
            retry ? 'retry' : trigger,
            sink,
            start: at ?? Duration.zero,
          )
        : null;
    _index = index;
    _ready = false;
    _order.moveTo(index);
    if (!retry) {
      _retried = false;
      _history.start(item.videoId);
    }
    mediaItem.add(item.toMediaItem());
    _loading = true;
    _broadcast();
    try {
      await _open(item, token, trace, play: play, at: at, fresh: retry);
    } on _SourceError catch (e) {
      if (token == _token) await _recover(index, e.error, at: at);
    } on Object catch (e) {
      trace?.failed(e);
      if (token == _token) await _fail(item, e);
    } finally {
      if (token == _token) {
        _loading = false;
        _broadcast();
      }
    }
  }

  Future<void> _open(
    QueueItem item,
    int token,
    PlayTrace? trace, {
    required bool play,
    Duration? at,
    bool fresh = false,
  }) async {
    final src = await _resolver.resolve(item, fresh: fresh);
    if (token != _token) return;
    trace?.resolved(src.label);
    final Duration? length;
    try {
      length = await _engine.setSource(src.uri, headers: src.headers);
    } on Object catch (e) {
      trace?.failed(e);
      throw _SourceError(e);
    }
    if (token != _token) return;
    trace?.opened();
    if (length != null) mediaItem.add(item.toMediaItem(duration: length));
    if (at != null) await _engine.seek(at);
    _failStreak = 0;
    if (play) unawaited(_engine.play());
    _prefetchNext();
  }

  /// Extracts the next item's stream while this one plays (no gap later).
  void _prefetchNext() {
    final next = _order.peekNext(wrap: _repeat != AudioServiceRepeatMode.none);
    if (next == null || next == _index) return;
    _resolver.prefetch(_items[next]);
  }

  /// A rejected / expired YouTube stream is re-resolved exactly once.
  Future<void> _recover(int index, Object error, {Duration? at}) async {
    final item = _items[index];
    if (item is! YoutubeItem || _retried) return await _fail(item, error);
    _retried = true;
    await _load(index, play: true, at: at, retry: true);
  }

  Future<void> _fail(QueueItem item, Object error) async {
    _errors.add(PlayerError(item, error));
    _failStreak++;
    final next = _failStreak < _items.length
        ? _order.next(wrap: _repeat != AudioServiceRepeatMode.none)
        : null;
    if (next == null) {
      await _engine.stop();
      return;
    }
    await _load(next, play: true, trigger: 'auto');
  }

  void _onEngineError(Object error) {
    final i = _index;
    if (i == null || _loading || !_ready) return;
    unawaited(_recover(i, error, at: _engine.position));
  }

  void _onState(EngineState s) {
    _engineState = s;
    if (s == EngineState.ready) _ready = true;
    if (s == EngineState.completed && !_loading) unawaited(_onCompleted());
    _broadcast();
  }

  Future<void> _onCompleted() async {
    if (_repeat == AudioServiceRepeatMode.one) {
      _history.start(currentItem?.videoId);
      await _engine.seek(Duration.zero);
      return await play();
    }
    final next = _order.next(wrap: _repeat != AudioServiceRepeatMode.none);
    if (next != null) return await _load(next, play: true, trigger: 'auto');
    await _engine.pause();
    await _engine.seek(Duration.zero);
  }

  void _reportHistory(String videoId) => unawaited(_sendHistory(videoId));

  Future<void> _sendHistory(String videoId) async {
    try {
      await _backend.addHistoryItem(videoId);
    } on BackendException catch (e) {
      if (e.code == ErrorCode.notLoggedIn) return;
      if (e.code == ErrorCode.youtubeUnavailable) return;
      if (e.code == ErrorCode.network) return; // offline: a local copy played
      _errors.add(PlayerError(currentItem, e));
    }
  }

  void _broadcast() => playbackState.add(
    buildPlaybackState(
      playing: _engine.playing,
      resolving: _loading,
      engineState: _engineState,
      position: _engine.position,
      queueIndex: _index,
      shuffleMode: _shuffle,
      repeatMode: _repeat,
    ),
  );

  /// Cancels subscriptions and releases the engine.
  Future<void> dispose() async {
    _token++;
    for (final s in _subs) {
      await s.cancel();
    }
    _resolver.dispose();
    await _errors.close();
    await _engine.dispose();
  }
}
