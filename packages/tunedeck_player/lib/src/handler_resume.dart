part of 'audio_handler.dart';

/// Every this much playhead the queue and the resume point are saved, so a
/// killed process loses a few seconds at most.
const Duration _checkpointEvery = Duration(seconds: 5);

/// A seek is saved once seeking has been still this long: a scrub or a run
/// of double-taps writes once, at the spot it ends on.
const Duration _seekSettle = Duration(milliseconds: 500);

/// Per-item resume points (episodes, long videos) and the periodic save.
mixin _Resume on _HandlerCore {
  /// The playhead of the last checkpoint (the start, after a load).
  Duration _lastCheckpoint = Duration.zero;

  /// Resume-point writes: one at a time, in order; never fails.
  Future<void> _positionSaved = Future<void>.value();

  /// Pending save of the last seek.
  Timer? _seekSave;

  @override
  void _checkpoint() {
    unawaited(_persistNow());
    _remember();
  }

  @override
  void _onTick(Duration position) {
    if (!_engine.playing || _loaded == null) return;
    if ((position - _lastCheckpoint).abs() < _checkpointEvery) return;
    _lastCheckpoint = position;
    _checkpoint();
  }

  /// A seek to [to] landed: save the queue and the resume point once seeking
  /// settles. Paused, nothing else would (no pause, no ticks); playing, the
  /// next tick must not save the jump a second time.
  void _seeked(Duration to) {
    _lastCheckpoint = to;
    _seekSave?.cancel();
    final loaded = _loaded;
    final remembered = loaded != null && remembers(loaded.item, loaded.length);
    if (!_savesQueue && !remembered) return; // nothing to write
    _seekSave = Timer(_seekSettle, _checkpoint);
  }

  @override
  Future<void> dispose() async {
    _seekSave?.cancel();
    await super.dispose();
  }

  /// Saves the loaded item's playhead as its resume point; a finished item
  /// (or a music track, which never resumes) has none.
  @override
  void _remember() {
    final loaded = _loaded;
    if (loaded == null || !remembers(loaded.item, loaded.length)) return;
    final at = _engine.position;
    final done =
        _engineState == EngineState.completed || finished(at, loaded.length);
    final key = resumeKey(loaded.item);
    _positionSaved = _positionSaved
        .then((_) => _backend.savePosition(key, done ? null : at))
        .then<void>(
          (_) {},
          onError: (Object e, StackTrace st) => developer.log(
            'resume point save failed',
            error: e,
            stackTrace: st,
          ),
        );
  }

  /// The saved resume point of [item] (never throws), after any pending
  /// write (leaving an item and coming straight back reads the new one).
  /// Noted as the load's start, so a snapshot taken while the source still
  /// resolves keeps it.
  Future<Duration?> _resumePoint(QueueItem item, int token) async {
    if (!mayResume(item)) return null;
    await _positionSaved;
    try {
      final at = await _backend.loadPosition(resumeKey(item));
      if (token == _token) _startAt = at;
      return at;
    } on Object catch (e, st) {
      developer.log('resume point unreadable', error: e, stackTrace: st);
      return null;
    }
  }
}
