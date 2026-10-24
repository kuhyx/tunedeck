part of 'audio_handler.dart';

/// Failed opens. A YouTube stream is re-resolved once (it may have expired),
/// then the queue moves on. An episode or file has one fixed URL: it is
/// reopened once at the same playhead, then held there, paused, with the
/// error shown, until PLAY tries again; it never skips or restarts at 0.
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
    if (item is YoutubeItem) return await _fail(item, error);
    _held = at ?? Duration.zero;
    _errors.add(PlayerError(item, error));
    reportBreak(error, null, where: 'player');
    await _engine.pause();
    _checkpoint(); // an already-paused engine reports no pause to save on
    _broadcast();
  }

  @override
  Future<void> _fail(QueueItem item, Object error) async {
    _errors.add(PlayerError(item, error));
    reportBreak(error, null, where: 'player');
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
}
