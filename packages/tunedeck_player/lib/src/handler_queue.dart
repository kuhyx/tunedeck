part of 'audio_handler.dart';

/// The editable queue. Positions are in PLAY order ([entries], what the
/// queue list shows); `queue` / `queueIndex` stay in natural order.
mixin _QueueEditing on _Persistence {
  /// The queue in play order, each entry with its unique id.
  List<QueueEntry> get entries => _q.entries;

  /// Natural queue indices in play order.
  List<int> get playOrder => _order.order;

  Future<void> _replace(
    List<QueueItem> items, {
    int start = 0,
    bool play = true,
    Duration? at,
  }) async {
    _q.replace(items, start: start);
    _queueSet = true;
    _failStreak = 0;
    _publishQueue();
    if (items.isEmpty) return await _emptied();
    await _load(start, play: play, at: at);
  }

  Future<void> _emptied() async {
    mediaItem.add(null);
    await stop();
  }

  /// Replaces the queue with [snapshot], loaded paused at its index and
  /// position. [extender] resumes the radio (keeping the snapshot's tag);
  /// without one the radio ends.
  Future<void> restore(
    QueueSnapshot snapshot, {
    QueueExtender? extender,
  }) async {
    final items = snapshot.items;
    _setExtender(extender, snapshot.radioTag);
    final at = snapshot.position > Duration.zero ? snapshot.position : null;
    _restoredAt = at;
    try {
      final start = min(max(snapshot.index, 0), max(items.length - 1, 0));
      await _replace(items, start: start, play: false, at: at);
    } finally {
      _restoredAt = null;
    }
  }

  /// "Play next": [more] plays right after the current item, in play order
  /// (also with shuffle on). Starts an empty queue.
  Future<void> insertNext(List<QueueItem> more) =>
      _edit(more, () => _q.insertNext(more));

  /// "Add to queue": [more] goes to the end (of the play order too).
  /// Starts an empty queue.
  Future<void> addItems(List<QueueItem> more) =>
      _edit(more, () => _q.append(more));

  Future<void> _edit(List<QueueItem> more, void Function() change) async {
    if (_items.isEmpty) return await _replace(more);
    _changed(change);
  }

  /// Applies [change], publishes, re-prefetches when the next entry moved.
  void _changed(void Function() change) {
    final before = _upcoming();
    change();
    _publishQueue();
    _broadcast();
    _refetchIf(before);
  }

  /// Moves the entry at play position [from] to [to]; out-of-range
  /// positions are ignored. Shuffle off reorders the queue itself; shuffle
  /// on only the play order (turning shuffle off restores natural order).
  Future<void> moveItem(int from, int to) async {
    final n = _items.length;
    if (from == to || min(from, to) < 0 || max(from, to) >= n) return;
    _changed(() => _q.move(from, to));
  }

  /// Removes the entry at play position [position]. Removing the current
  /// item plays its follower (paused if it was paused); with nothing after
  /// it the one before is loaded paused (or the first, with repeat on). The
  /// last entry leaves the queue empty and stopped.
  Future<void> removeAt(int position) async {
    if (position < 0 || position >= _items.length) return;
    final current = position == _order.position;
    final playing = _engine.playing;
    _changed(() => _q.removeAt(position));
    if (_items.isEmpty) return await _emptied();
    if (!current) return;
    final follows = position < _items.length;
    final wrap = _repeat != AudioServiceRepeatMode.none;
    final order = _order.order;
    final next = follows ? order[position] : (wrap ? order.first : order.last);
    final play = playing && (follows || wrap);
    if (!play) await _engine.pause();
    await _load(next, play: play);
  }
}
