part of 'audio_handler.dart';

/// Saves [snapshot]s to a [QueueStore]: debounced after queue changes and
/// transitions, immediately whenever playback stops playing (pause).
mixin _Persistence on _AutoExtend {
  QueueStore? get _store;
  Duration get _saveDelay;
  Timer? _saveTimer;

  /// The save chain: one write at a time, in order; never fails.
  Future<void> _saved = Future<void>.value();

  /// The playhead a restore is still opening at.
  Duration? _restoredAt;

  /// No save until a queue was set or restored: just_audio replays
  /// `playing == false` at startup, which must not wipe the saved queue.
  bool _queueSet = false;

  /// The queue as [_QueueEditing.restore] takes it back: play order, the
  /// current position, playhead (where a new item opens while it resolves),
  /// radio tag.
  QueueSnapshot get snapshot => QueueSnapshot(
    items: [for (final i in _order.order) _items[i]],
    index: _order.position,
    position:
        _restoredAt ??
        _held ??
        (_loading ? _startAt ?? Duration.zero : _engine.position),
    radioTag: _radioTag,
  );

  @override
  bool get _savesQueue => _store != null && _queueSet;

  @override
  void _persistSoon() {
    if (_store == null || !_queueSet) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, () => unawaited(_persistNow()));
  }

  @override
  Future<void> _persistNow() {
    final store = _store;
    if (store == null || !_queueSet) return _saved;
    _saveTimer?.cancel();
    final snap = snapshot;
    return _saved = _saved
        .then((_) => store.save(snap))
        .then<void>(
          (_) {},
          onError: (Object e, StackTrace st) =>
              developer.log('queue save failed', error: e, stackTrace: st),
        );
  }

  @override
  Future<void> dispose() async {
    _saveTimer?.cancel();
    await super.dispose();
  }
}
