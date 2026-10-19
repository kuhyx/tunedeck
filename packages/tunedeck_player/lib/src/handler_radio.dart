part of 'audio_handler.dart';

/// The extender is asked when this many or fewer items follow the current.
const int _extendBelow = 3;

/// Auto-extending queue (radio): a [QueueExtender] appends more items when
/// the queue runs low. Only replacing the queue ends it; edits keep it.
mixin _AutoExtend on _HandlerCore {
  final _radio = StreamController<bool>.broadcast();
  QueueExtender? _extender;
  String? _radioTag;

  /// Bumped per queue replacement; answers for an older queue are dropped.
  int _radioGen = 0;

  /// The generation with an extender call in flight (one at a time).
  int? _extendingGen;

  /// Whether an extender keeps the queue going (radio).
  bool get radioActive => _extender != null;

  /// [radioActive] changes.
  Stream<bool> get radioActiveStream => _radio.stream;

  /// The opaque tag given with the extender (the app's radio playlist id);
  /// `null` when no radio runs.
  String? get radioTag => _radioTag;

  /// A new queue: [extender] (or none) takes over from the old one.
  void _setExtender(QueueExtender? extender, String? tag) {
    final was = radioActive;
    _radioGen++;
    _extender = extender;
    _radioTag = extender == null ? null : tag;
    if (was != radioActive) _radio.add(radioActive);
  }

  @override
  void _maybeExtend() {
    final extender = _extender;
    if (extender == null || _extendingGen == _radioGen) return;
    if (_items.isEmpty) return;
    if (_order.length - _order.position - 1 > _extendBelow) return;
    unawaited(_extend(extender, _radioGen, _items[_order.order.last]));
  }

  /// Appends [extender]'s answer minus tracks already queued. Errors are
  /// logged; the next transition or edit asks again.
  Future<void> _extend(QueueExtender extender, int gen, QueueItem last) async {
    _extendingGen = gen;
    try {
      final more = await extender(last);
      if (gen != _radioGen || _items.isEmpty) return;
      final seen = {for (final i in _items) _trackKey(i)};
      final fresh = [
        for (final m in more)
          if (seen.add(_trackKey(m))) m,
      ];
      if (fresh.isEmpty) return;
      final before = _upcoming();
      _q.append(fresh);
      _publishQueue();
      _refetchIf(before);
    } on Object catch (e, st) {
      developer.log('queue extender failed', error: e, stackTrace: st);
    } finally {
      if (_extendingGen == gen) _extendingGen = null;
    }
  }

  /// The underlying track: the YouTube video id for YouTube items and
  /// downloads of them, so a radio does not re-add a downloaded seed.
  static String _trackKey(QueueItem item) => item.sponsorVideoId ?? item.id;

  @override
  Future<void> dispose() async {
    await _radio.close();
    await super.dispose();
  }
}
