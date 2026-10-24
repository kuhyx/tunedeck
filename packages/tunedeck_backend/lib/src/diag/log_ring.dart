/// The in-memory end of the app log: the newest lines, numbered.
library;

import 'dart:collection';

/// Severity of one log line.
enum LogLevel {
  /// Normal events (lifecycle, uploads).
  info('I'),

  /// Something failed but was handled (a backend error reply).
  warn('W'),

  /// Uncaught errors and reported failures.
  error('E');

  new(this.letter);

  /// One-letter tag in the formatted line (logcat style).
  final String letter;
}

/// One captured line; [seq] rises by one per line for the app's lifetime.
class LogLine {
  /// Creates a line.
  const new({
    required this.seq,
    required this.time,
    required this.level,
    required this.where,
    required this.message,
  });

  /// Position in the app-lifetime sequence (first line is 1).
  final int seq;

  /// When it was logged (UTC).
  final DateTime time;

  /// Severity.
  final LogLevel level;

  /// The subsystem that logged it (`backend`, `flutter`, `upload`, ...).
  final String where;

  /// The (already redacted) text.
  final String message;

  /// `2026-10-24T09:05:07.000Z E backend: message`.
  String format() =>
      '${time.toUtc().toIso8601String()} ${level.letter} $where: $message';
}

/// Ring buffer of the newest [capacity] lines.
class LogRing {
  /// Creates an empty ring.
  new({this.capacity = 1000});

  /// How many lines are kept.
  final int capacity;

  final Queue<LogLine> _lines = Queue();
  int _seq = 0;

  /// Seq of the newest line (0 before the first).
  int get lastSeq => _seq;

  /// The kept lines, oldest first.
  List<LogLine> get lines => List.unmodifiable(_lines);

  /// Appends a line, dropping the oldest past [capacity].
  LogLine add(LogLevel level, String where, String message, DateTime time) {
    final line = LogLine(
      seq: ++_seq,
      time: time.toUtc(),
      level: level,
      where: where,
      message: message,
    );
    _lines.addLast(line);
    while (_lines.length > capacity) {
      _lines.removeFirst();
    }
    return line;
  }

  /// Kept lines with seq greater than [seq], oldest first.
  List<LogLine> since(int seq) => [
    for (final l in _lines)
      if (l.seq > seq) l,
  ];

  /// The newest [n] lines, formatted, oldest first.
  List<String> tail(int n) {
    final kept = _lines.length > n ? _lines.skip(_lines.length - n) : _lines;
    return [for (final l in kept) l.format()];
  }
}
