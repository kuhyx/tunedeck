part of 'audio_handler.dart';

/// Title correction and history reporting, split from [_HandlerCore]
/// (250-line cap).
extension on _HandlerCore {
  /// Swaps [item] for a copy titled [title] (the core's untranslated
  /// StreamInfo.title) in the queue and the media session, so every later
  /// view of it shows the original. Returns the item now in the queue.
  QueueItem _retitle(QueueItem item, String? title) {
    final i = _index;
    if (title == null || i == null || !identical(_items[i], item)) return item;
    final named = item.retitled(title);
    if (named == null) return item;
    _items[i] = named;
    queue.add([for (final q in _items) q.toMediaItem()]);
    mediaItem.add(named.toMediaItem());
    return named;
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
}
