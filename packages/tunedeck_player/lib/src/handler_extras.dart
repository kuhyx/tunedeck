part of 'audio_handler.dart';

/// Queue publishing, prefetch, title correction and history reporting,
/// split from [_HandlerCore] (250-line cap).
extension on _HandlerCore {
  /// Publishes the queue (entry ids in `extras['entry']`) and lets the
  /// auto-extender and the store react.
  void _publishQueue() {
    queue.add([
      for (var i = 0; i < _q.length; i++)
        _items[i].toMediaItem().copyWith(extras: {'entry': _q.ids[i]}),
    ]);
    _maybeExtend();
    _persistSoon();
  }

  /// Id of the entry that plays next.
  String? _upcoming() =>
      _q.upcoming(wrap: _repeat != AudioServiceRepeatMode.none);

  /// Re-prefetches when an edit changed the entry that plays next.
  void _refetchIf(String? before) {
    if (_ready && _upcoming() != before) _prefetchNext();
  }

  /// Extracts the next item's stream while this one plays (no gap later).
  void _prefetchNext() {
    final next = _order.peekNext(wrap: _repeat != AudioServiceRepeatMode.none);
    if (next == null || next == _index) return;
    _resolver.prefetch(_items[next]);
  }

  /// Swaps [item] for a copy titled [title] (the core's untranslated
  /// StreamInfo.title) in the queue and the media session, so every later
  /// view of it shows the original. Returns the item now in the queue.
  QueueItem _retitle(QueueItem item, String? title) {
    final i = _index;
    if (title == null || i == null || !identical(_items[i], item)) return item;
    final named = item.retitled(title);
    if (named == null) return item;
    _items[i] = named;
    _publishQueue();
    mediaItem.add(named.toMediaItem());
    return named;
  }

  void _reportHistory(String videoId) => unawaited(_sendHistory(videoId));

  Future<void> _sendHistory(String videoId) async {
    try {
      await _backend.addHistoryItem(videoId);
    } on BackendException catch (e, s) {
      if (e.code == ErrorCode.notLoggedIn) return;
      if (e.code == ErrorCode.youtubeUnavailable) return;
      if (e.code == ErrorCode.network) return; // offline: a local copy played
      _errors.add(PlayerError(currentItem, e));
      reportBreak(e, s, where: 'player: history');
    }
  }
}
