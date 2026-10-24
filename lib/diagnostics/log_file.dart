/// The on-disk end of the app log: one file per UTC day, newest 3 kept.
library;

import 'dart:async';
import 'dart:io';

final RegExp _dayFile = RegExp(r'^tunedeck-(\d{4}-\d{2}-\d{2})\.log$');

/// Appends formatted lines to `tunedeck-<yyyy-mm-dd>.log` in [dir].
///
/// Writes are queued and never throw: a full disk must not break logging.
class LogFile {
  /// Logs into [dir] (created unless [create] is false).
  new(this.dir, {required this._clock, this._create = true});

  /// The log directory.
  final Directory dir;

  /// Day files kept (today included).
  static const int keepDays = 3;

  final DateTime Function() _clock;
  final bool _create;
  Future<void> _queue = Future.value();
  String? _day;

  /// Completes when every append so far has hit the disk (or failed).
  Future<void> get flushed => _queue;

  /// Queues [line] for today's file.
  void append(String line) {
    final t = _clock().toUtc();
    final day = '${t.year}-${_two(t.month)}-${_two(t.day)}';
    _queue = _queue.then((_) => _write(day, '$line\n'));
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  Future<void> _write(String day, String text) async {
    try {
      if (_create) await dir.create(recursive: true);
      await File('${dir.path}/tunedeck-$day.log')
          .writeAsString(text, mode: FileMode.append);
      if (_day != day) {
        _day = day;
        await _prune();
      }
    } on Object {
      // Logging must never fail the app.
    }
  }

  Future<void> _prune() async {
    final days = <String>[
      await for (final f in dir.list())
        if (_dayFile.firstMatch(f.uri.pathSegments.last) case final m?) m[1]!,
    ]..sort();
    if (days.length <= keepDays) return;
    for (final d in days.take(days.length - keepDays)) {
      await File('${dir.path}/tunedeck-$d.log').delete();
    }
  }
}
