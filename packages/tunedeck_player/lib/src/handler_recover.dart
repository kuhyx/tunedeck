part of 'audio_handler.dart';

/// Failed opens. A YouTube stream is re-resolved once (it may have expired),
/// then the queue moves on. An episode or file has one fixed URL: it is
/// reopened once at the same playhead, then held there, paused, with the
/// error shown, until PLAY tries again; it never skips or restarts at 0.
/// Without a connection a YouTube item is held the same way.
mixin _Recovery on _HandlerCore {
  @override
  Future<void> _recover(
    int index,
    Object error, {
    Duration? at,
    bool play = true,
  }) async {
    final item = _items[index];
    if (!_retried) {
      _retried = true;
      return await _load(index, play: play, at: at, retry: true);
    }
    if (item is YoutubeItem && !isConnectionFailure(error)) {
      return await _fail(item, error);
    }
    await _hold(error, at);
  }

  /// Stays on the current item, paused at [at], with [error] shown, until
  /// PLAY opens it again (re-resolving a YouTube stream).
  Future<void> _hold(Object error, Duration? at) async {
    final item = _items[_index!];
    _held = at ?? Duration.zero;
    _errors.add(PlayerError(item, error));
    reportBreak(error, null, where: 'player');
    await _engine.pause();
    _checkpoint(); // an already-paused engine reports no pause to save on
    _broadcast();
  }

  /// Gives up on [item] and moves on. With no connection the queue holds
  /// instead: every next track would fail the same way. A stream the engine
  /// cannot read (expired, cut off) is skipped quietly; it is reported only
  /// when it happens to every item of the queue.
  @override
  Future<void> _fail(QueueItem item, Object error) async {
    if (isConnectionFailure(error)) return await _hold(error, _startAt);
    _errors.add(PlayerError(item, error));
    _failStreak++;
    final next = _failStreak < _items.length
        ? _order.next(wrap: _repeat != AudioServiceRepeatMode.none)
        : null;
    if (error is! PlayerException || next == null) {
      reportBreak(error, null, where: 'player');
    }
    if (next == null) {
      await _engine.stop();
      return;
    }
    await _load(next, play: true, trigger: 'auto');
  }
}
