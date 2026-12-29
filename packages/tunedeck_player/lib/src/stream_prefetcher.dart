/// Speculative stream extraction with a hard ceiling on what it asks YouTube.
library;

import 'dart:async';

import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Whether a failure looks like YouTube pushing back (429, bot check).
final RegExp _rateLimited = RegExp(
  '429|too many requests|rate.?limit|sign in to confirm(?! your age)|not a bot',
  caseSensitive: false,
);

/// Called with every successful speculative extraction (the Android host
/// pre-connects to the stream's server so the tap skips DNS + TLS); `hint` is
/// true for a row on screen, false for the next queue item.
typedef StreamReady = void Function(StreamInfo info, {required bool hint});

/// A started extraction and when it started.
typedef _Entry = ({Future<StreamInfo> info, DateTime at});

/// A queued start: a row hint (fast path only) or the next queue item.
typedef _Want = ({String id, ExtractMode mode, bool hint});

/// Keeps a few extractions warm so a tap needs no network round trip.
///
/// Rate-limit budget, all enforced here: at most [maxInFlight] extractions
/// run at once, an id is requested once per [ttl] (and not again for
/// [failedFor] after a failure), row hints are limited to [hintBudget] starts
/// per [hintWindow], and any rate-limit-looking error pauses every
/// speculative start for [backoff].
class StreamPrefetcher {
  /// Creates the prefetcher; [isLocal] tells it which tracks need no stream.
  new(
    this._backend,
    this._isLocal, {
    DateTime Function()? now,
    this.debounce = const Duration(milliseconds: 250),
    this.onReady,
  }) : _now = now ?? DateTime.now;

  /// Told about each successful extraction made by [request] / [hint].
  final StreamReady? onReady;

  /// googlevideo URLs expire after ~6 h; older extractions are refetched.
  final Duration ttl = const Duration(hours: 5);

  /// Pause after a rate-limit-looking error.
  final Duration backoff = const Duration(minutes: 5);

  /// How long a failed id is left alone.
  final Duration failedFor = const Duration(minutes: 10);

  /// Row hints allowed per [hintWindow].
  static const int hintBudget = 15;

  /// Window of [hintBudget].
  static const Duration hintWindow = Duration(minutes: 5);

  /// Extractions in flight at once.
  static const int maxInFlight = 2;

  /// Rows prefetched per batch of shown rows.
  static const int shownRows = 3;

  /// Extractions kept (shown rows, the next queue item, a spare or two).
  static const int capacity = 6;

  /// Quiet time before a batch of shown rows is acted on.
  final Duration debounce;

  final Backend _backend;
  final Future<bool> Function(Track) _isLocal;
  final DateTime Function() _now;
  final Map<String, _Entry> _cache = {};
  final Set<String> _inFlight = {};
  final List<_Want> _queue = [];
  final List<Track> _pending = [];
  final List<DateTime> _hintStarts = [];
  final Map<String, DateTime> _failedAt = {};
  List<String> _shown = const [];
  DateTime? _pausedUntil;
  Timer? _timer;

  /// Whether speculative starts are paused after a rate-limit signal.
  bool get paused => _pausedUntil?.isAfter(_now()) ?? false;

  /// Whether a usable extraction of [id] exists or is running.
  bool has(String id) => _fresh(id) != null;

  _Entry? _fresh(String id) {
    final hit = _cache[id];
    return hit == null || _now().difference(hit.at) > ttl ? null : hit;
  }

  /// A fresh extraction of [id], consumed (a URL is used once; a retry after
  /// a source error extracts anew). Also cancels a queued start of it.
  Future<StreamInfo>? take(String id) {
    _queue.removeWhere((w) => w.id == id);
    final hit = _fresh(id);
    _cache.remove(id);
    return hit?.info;
  }

  /// Forgets [id] (a rejected URL must not be served again).
  void discard(String id) {
    _cache.remove(id);
    _queue.removeWhere((w) => w.id == id);
  }

  /// Warms [id] (the next queue item): ahead of row hints in the queue.
  void request(String id, {ExtractMode mode = ExtractMode.auto}) {
    if (paused || has(id) || _inFlight.contains(id)) return;
    _queue.insert(0, (id: id, mode: mode, hint: false));
    _pump();
  }

  /// A row was shown. Rows arrive top first; after [debounce] the first
  /// [shownRows] of the batch replace the previous set (older, unstarted
  /// ones are dropped), so the rows a user most likely taps get the budget.
  void hint(Track track) {
    if (paused || _pending.any((t) => t.videoId == track.videoId)) return;
    _pending.add(track);
    _timer ??= Timer(debounce, _flush);
  }

  /// Reports a failed user-initiated extraction (rate limits pause us too).
  void noteFailure(Object error) {
    if (_rateLimited.hasMatch('$error')) {
      _pausedUntil = _now().add(backoff);
      _queue.clear();
      _pending.clear();
    }
  }

  void _flush() {
    _timer = null;
    final batch = _pending.take(shownRows).toList();
    _pending.clear();
    _shown = [for (final t in batch) t.videoId];
    _queue.removeWhere((w) => w.hint && !_shown.contains(w.id));
    for (final t in batch) {
      unawaited(_queueHint(t));
    }
  }

  Future<void> _queueHint(Track t) async {
    final id = t.videoId;
    if (paused || has(id) || _inFlight.contains(id)) return;
    final failed = _failedAt[id];
    if (failed != null && _now().difference(failed) < failedFor) return;
    bool local;
    try {
      local = await _isLocal(t);
    } on Object {
      local = false;
    }
    if (local || !_shown.contains(id) || paused) return;
    _queue.add((id: id, mode: ExtractMode.fast, hint: true));
    _pump();
  }

  bool _budgetLeft() {
    final cutoff = _now().subtract(hintWindow);
    _hintStarts.removeWhere((t) => t.isBefore(cutoff));
    return _hintStarts.length < hintBudget;
  }

  void _pump() {
    while (!paused && _inFlight.length < maxInFlight && _queue.isNotEmpty) {
      final want = _queue.removeAt(0);
      if (has(want.id) || _inFlight.contains(want.id)) continue;
      if (want.hint) {
        if (!_budgetLeft()) continue;
        _hintStarts.add(_now());
      }
      _start(want);
    }
  }

  void _start(_Want want) {
    final id = want.id;
    final info = _backend.extractAudio(id, mode: want.mode);
    final entry = (info: info, at: _now());
    _cache[id] = entry;
    _inFlight.add(id);
    while (_cache.length > capacity) {
      _cache.remove(_cache.keys.first);
    }
    unawaited(
      entry.info
          .then<void>(
            (info) => onReady?.call(info, hint: want.hint),
            onError: (Object e) {
              if (identical(_cache[id], entry)) _cache.remove(id);
              _failedAt[id] = _now();
              noteFailure(e);
            },
          )
          .whenComplete(() {
            _inFlight.remove(id);
            _pump();
          }),
    );
  }

  /// Cancels the pending batch timer.
  void dispose() => _timer?.cancel();
}
