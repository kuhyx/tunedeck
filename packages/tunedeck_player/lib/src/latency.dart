/// Tap-to-audible timing for every play, handed to a host sink.
library;

import 'package:tunedeck_player/src/queue_item.dart';

/// Receives one JSON-able record per play. The Android host writes it to
/// logcat (tag `tunedeck.latency`) and a capped file; absent elsewhere.
typedef LatencySink = void Function(Map<String, Object?> record);

/// Where a source came from, as logged: `local`, `prefetched` (a cached
/// extraction; `origin` says who made it), `innertube`, `ytdlp` (fresh
/// extractions) or `episode`.
typedef SourceLabel = ({String source, String? origin});

/// Times one load: request -> resolved -> opened by the engine -> audible.
///
/// "Audible" is the first playhead tick that has advanced while the engine
/// plays (just_audio reports `playing` while still buffering); the tick is
/// back-dated by how far it advanced, so the 200 ms tick period does not
/// inflate the number.
class PlayTrace {
  /// Starts the clock now; [nowMs] is injectable (default: a stopwatch).
  new(
    QueueItem item,
    this._trigger,
    this._sink, {
    this._start = Duration.zero,
    int Function()? nowMs,
  }) : _id = item.videoId ?? item.id,
       _nowMs = nowMs ?? _stopwatchMs();

  final String _id;
  final String _trigger;
  final LatencySink _sink;
  Duration _start;
  final int Function() _nowMs;
  SourceLabel? _label;
  int? _resolvedMs;
  int? _openedMs;
  bool _done = false;

  static int Function() _stopwatchMs() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMilliseconds;
  }

  /// The source was resolved to a URI.
  void resolved(SourceLabel label) {
    _label = label;
    _resolvedMs = _nowMs();
  }

  /// The engine accepted the source (ready to play), opened [at] a resume
  /// point when one was given.
  void opened({Duration? at}) {
    _openedMs = _nowMs();
    if (at != null) _start = at;
  }

  /// A playhead tick; the first advancing one while playing ends the trace.
  void onPosition(Duration at, {required bool playing}) {
    final opened = _openedMs;
    if (_done || opened == null || !playing || at <= _start) return;
    final back = _nowMs() - (at - _start).inMilliseconds;
    _finish('play', playMs: back < opened ? opened : back);
  }

  /// The load failed before any sound.
  void failed(Object error) => _finish('play_failed', error: '$error');

  void _finish(String event, {int? playMs, String? error}) {
    if (_done) return;
    _done = true;
    _sink({
      't': DateTime.now().millisecondsSinceEpoch,
      'side': 'app',
      'event': event,
      'video_id': _id,
      'trigger': _trigger,
      'source': _label?.source,
      'origin': _label?.origin,
      'resolve_ms': _resolvedMs,
      'ready_ms': _openedMs,
      'play_ms': playMs,
      'error': error,
    });
  }
}
