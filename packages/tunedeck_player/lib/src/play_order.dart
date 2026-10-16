/// Shuffle-aware traversal order over the queue.
library;

import 'dart:math';

/// Maps "next/previous" onto queue indices, with or without shuffle.
class PlayOrder {
  /// Creates an empty order; [random] makes shuffles deterministic in tests.
  new({Random? random}) : _random = random ?? Random();

  final Random _random;
  List<int> _order = const [];
  int _pos = 0;

  /// Whether shuffle is on.
  bool get shuffled => _shuffled;
  bool _shuffled = false;

  /// The queue index currently playing, or `null` when empty.
  int? get current => _order.isEmpty ? null : _order[_pos];

  /// Rebuilds for a queue of [length] items, positioned on [start].
  void reset(int length, int start) {
    _order = List.generate(length, (i) => i);
    _pos = start;
    if (_shuffled) _shuffleKeeping(start);
  }

  /// Turns shuffle on (current item stays first) or off (natural order).
  void setShuffle({required bool on}) {
    final now = current;
    _shuffled = on;
    if (now == null) return;
    _order = List.generate(_order.length, (i) => i);
    _pos = now;
    if (on) _shuffleKeeping(now);
  }

  void _shuffleKeeping(int first) {
    final rest = [
      for (final i in _order)
        if (i != first) i,
    ]..shuffle(_random);
    _order = [first, ...rest];
    _pos = 0;
  }

  /// Advances; wraps to the start when [wrap], else returns `null` at the end.
  int? next({required bool wrap}) {
    if (_order.isEmpty) return null;
    if (_pos + 1 < _order.length) return _order[++_pos];
    if (!wrap) return null;
    _pos = 0;
    return _order[_pos];
  }

  /// What [next] would return, without moving.
  int? peekNext({required bool wrap}) {
    if (_order.isEmpty) return null;
    if (_pos + 1 < _order.length) return _order[_pos + 1];
    return wrap ? _order.first : null;
  }

  /// Steps back; wraps to the end when [wrap], else `null` at the start.
  int? previous({required bool wrap}) {
    if (_order.isEmpty) return null;
    if (_pos > 0) return _order[--_pos];
    if (!wrap) return null;
    _pos = _order.length - 1;
    return _order[_pos];
  }

  /// Appends [count] new queue indices after the existing ones.
  void append(int count) {
    final start = _order.length;
    _order = [..._order, for (var i = 0; i < count; i++) start + i];
  }

  /// Jumps to queue index [index].
  void moveTo(int index) => _pos = _order.indexOf(index);
}
