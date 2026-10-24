part of 'audio_handler.dart';

/// Opens a resolved source at its start: the explicit one (restore, retry),
/// else the item's resume point, looked up while the source resolves.
mixin _Opening on _Resume {
  @override
  Future<void> _open(
    QueueItem item,
    int token,
    PlayTrace? trace, {
    required bool play,
    Duration? at,
    bool fresh = false,
  }) async {
    final resume = at == null ? _resumePoint(item, token) : null;
    final src = await _resolver.resolve(item, fresh: fresh);
    if (token != _token) return;
    final start = at ?? await resume;
    if (token != _token) return;
    trace?.resolved(src.label);
    final shown = _retitle(item, src.title);
    final Duration? length;
    try {
      length = await _engine.setSource(
        src.uri,
        headers: src.headers,
        at: start,
      );
    } on Object catch (e) {
      trace?.failed(e);
      throw _SourceError(e);
    }
    if (token != _token) return;
    _loaded = (item: item, length: length ?? item.duration);
    _lastCheckpoint = start ?? Duration.zero;
    trace?.opened(at: start);
    _dubs.opened(shown, src);
    if (length != null) mediaItem.add(shown.toMediaItem(duration: length));
    _failStreak = 0;
    if (play) unawaited(_engine.play());
    _prefetchNext();
  }
}
