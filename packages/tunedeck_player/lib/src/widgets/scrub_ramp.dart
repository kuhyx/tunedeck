/// Hold-to-scrub speed ramp: 2x, 4x, 8x for a second each, then 16x.
library;

import 'dart:math';

/// Scrub speeds (multiples of real time), one per second of hold; the
/// last one holds from then on.
const List<int> _rates = [2, 4, 8, 16];

const int _second = Duration.microsecondsPerSecond;

/// Scrub speed after holding for [held].
int scrubRate(Duration held) {
  final tier = max(0, held.inMicroseconds) ~/ _second;
  return _rates[min(tier, _rates.length - 1)];
}

/// Media time covered after holding for [held]: [scrubRate] integrated.
Duration scrubOffset(Duration held) {
  var left = max(0, held.inMicroseconds);
  var covered = 0;
  for (final (i, rate) in _rates.indexed) {
    final span = i == _rates.length - 1 ? left : min(left, _second);
    covered += span * rate;
    left -= span;
  }
  return Duration(microseconds: covered);
}
