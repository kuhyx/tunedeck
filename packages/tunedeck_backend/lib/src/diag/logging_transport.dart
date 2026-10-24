/// Logs every failed core call (method, redacted params, duration, error).
library;

import 'dart:convert';

import 'package:tunedeck_backend/src/diag/diagnostics.dart';
import 'package:tunedeck_backend/src/diag/log_ring.dart';
import 'package:tunedeck_backend/src/diag/redact.dart';
import 'package:tunedeck_backend/src/json_backend.dart';
import 'package:tunedeck_backend/src/music_models.dart';

/// [Transport] decorator: error envelopes and throws are written to the
/// app log; results pass through untouched. Failed calls are logged, not
/// reported: the screen that shows the error decides whether to report it.
class LoggingTransport implements Transport {
  /// Wraps [inner]; logs to [diagnostics] (default: the installed one).
  new(this._inner, {this.diagnostics});

  final Transport _inner;

  /// Where lines go; null means [Diagnostics.instance] at call time.
  final Diagnostics? diagnostics;

  Diagnostics get _d => diagnostics ?? Diagnostics.instance;

  @override
  Future<Json> call(String method, Json params) async {
    final watch = Stopwatch()..start();
    try {
      final r = await _inner.call(method, params);
      if (r['error'] case final Json e) {
        _d.log(
          '$method failed after ${watch.elapsedMilliseconds} ms '
          '${_params(params)}: ${e['code']}: ${e['message']}',
          where: 'backend',
          level: LogLevel.warn,
        );
      }
      return r;
    } on Object catch (e) {
      _d.log(
        '$method threw $e after ${watch.elapsedMilliseconds} ms '
        '${_params(params)}',
        where: 'backend',
        level: LogLevel.error,
      );
      rethrow;
    }
  }

  static String _params(Json params) {
    final text = jsonEncode(redactParams(params));
    return text.length > 300 ? '${text.substring(0, 300)}…' : text;
  }
}
