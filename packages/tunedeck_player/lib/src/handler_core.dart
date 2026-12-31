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
    DownloadAhead? downloadAhead,
    this._latency,
    Random? random,
    Duration historyThreshold = const Duration(seconds: 30),
  }) : _backend = backend,
       _engine = engine,
       _resolver = SourceResolver(
         backend,
         localUrlFor,
         localCopyFor: localCopyFor,
         downloadAhead: downloadAhead,
         preload: (uri, headers, {required isNext}) =>
             engine.preload(uri, headers: headers, isNext: isNext),
       ),
       _q = QueueModel(random: random) {
    _history = HistoryTracker(_reportHistory, threshold: historyThreshold);
    _subs = [
      _engine.stateStream.listen(_onState),
      _engine.playingStream.listen((playing) {
        _broadcast();
        if (!playing) _checkpoint();
      }),
      _engine.positionStream.listen((p) {
        _history.onPosition(p, playing: _engine.playing);
        _trace?.onPosition(p, playing: _engine.playing);
        _onTick(p);
      }),
      _engine.errorStream.listen(_onEngineError),
      _engine.interruptions.listen(_onInterruption),
    ];
    _broadcast();
  }

  final Backend _backend;
  final AudioEngine _engine;
  final SourceResolver _resolver;
  final QueueModel _q;
  final LatencySink? _latency;
  PlayTrace? _trace;
  late final HistoryTracker _history;
  late final List<StreamSubscription<Object?>> _subs;
  final _errors = StreamController<PlayerError>.broadcast();
  final _dubs = AiDubTracker();

  PlayOrder get _order => _q.order;
  List<QueueItem> get _items => _q.items;

  /// Natural index of the loaded (or loading) item.
  int? get _index => _q.current;
  int _token = 0;
  bool _loading = false;
  bool _retried = false;

  /// Engine reached `ready` for the current open; earlier error events
  /// belong to a failed load that was already handled.
  bool _ready = false;
  int _failStreak = 0;
  EngineState _engineState = EngineState.idle;

  /// The current item's cover from its downloaded file, once written.
  Uri? _cover;

  /// Where the current load opens (null = the start), while it resolves.
  Duration? _startAt;

  /// The item the engine holds (opened, not still resolving) and its length.
  ({QueueItem item, Duration? length})? _loaded;

  /// A transient focus loss paused playback: resume when it ends.
  bool _resumeOnFocus = false;

  /// An episode / file that could not be reopened waits here, paused at
  /// this playhead, for PLAY to try again.
  Duration? _held;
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
    _remember(); // the outgoing item's resume point
    _loaded = null;
    _resumeOnFocus = false;
    _startAt = at;
    _held = null;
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
    _ready = false;
    _order.moveTo(index);
    _maybeExtend();
    _persistSoon();
    if (!retry) {
      _retried = false;
      _history.start(item.videoId);
      _dubs.start();
    }
    _cover = null;
    _show(item);
    unawaited(_findCover(item, token));
    _loading = true;
    _broadcast();
    try {
      await _open(item, token, trace, play: play, at: at, fresh: retry);
    } on _SourceError catch (e) {
      // `_index`, not `index`: an edit during the await may have shifted it.
      if (token == _token) {
        await _recover(_index!, e.error, at: at ?? _startAt, play: play);
      }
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
    _remember(); // finished: clears its resume point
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

  /// Hooks filled in by the mixins: ask the radio extender for more when
  /// the queue runs low; save a snapshot (debounced / now); open a source;
  /// save the queue and the resume point (on pause and every few seconds of
  /// playhead); react to focus changes.
  void _maybeExtend();
  void _persistSoon();
  Future<void> _persistNow();

  /// Whether [_persistNow] writes anything (a store, and a queue to save).
  bool get _savesQueue;
  Future<void> _open(
    QueueItem item,
    int token,
    PlayTrace? trace, {
    required bool play,
    Duration? at,
    bool fresh = false,
  });
  void _checkpoint();
  void _remember();
  void _onTick(Duration position);
  void _onInterruption(Interruption interruption);
  Future<void> _recover(
    int index,
    Object error, {
    Duration? at,
    bool play = true,
  });
  Future<void> _fail(QueueItem item, Object error);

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
    await _dubs.close();
    await _engine.dispose();
  }
}
