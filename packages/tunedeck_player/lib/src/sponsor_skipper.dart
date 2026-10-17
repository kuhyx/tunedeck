/// SponsorBlock on the playing item: auto-skip, mute, labels, highlight.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/audio_handler.dart';
import 'package:tunedeck_player/src/queue_item.dart';

/// Reads the current settings (master + per-category switches) on demand,
/// so a change in Settings applies on the next playhead tick.
typedef SponsorPrefs = AppSettings Function();

/// One automatic skip, for the "Skipped `category` · Undo" snackbar.
class SkipEvent {
  /// Records that [segment] was skipped.
  const new(this.segment);

  /// The segment skipped.
  final SponsorSegment segment;
}

/// Watches the handler's item and playhead and acts on SponsorBlock
/// segments. Lookups never block playback: they run after the item started
/// and any failure (offline, desktop) just means "no segments".
class SponsorSkipper extends ChangeNotifier {
  /// Binds to [_handler]; [enabled] false (no YouTube host) never looks up.
  new(this._handler, this._backend, this._prefs, {this._enabled = true}) {
    _subs = [
      _handler.mediaItem.listen((_) => _onItem()),
      _handler.positionStream.listen(_onPosition),
      _handler.playbackState.listen((_) => _onResolved()),
    ];
  }

  final TunedeckAudioHandler _handler;
  final Backend _backend;
  final SponsorPrefs _prefs;
  final bool _enabled;
  late final List<StreamSubscription<Object?>> _subs;
  final _skips = StreamController<SkipEvent>.broadcast();

  QueueItem? _item;
  int _token = 0;
  bool _asked = false;
  bool _muted = false;
  bool _wasResolving = false;
  List<SponsorSegment> _all = const [];

  /// Skipped and not yet left (a lagging tick must not skip twice). Only
  /// forgotten once the playhead is [_margin] clear of the segment, so the
  /// player settling just short of the end cannot announce it again.
  final Set<SponsorSegment> _inside = Set.identity();

  /// Skipped segments whose seek target the playhead has been seen at (the
  /// seek landed): a tick inside one again means it landed short.
  final Set<SponsorSegment> _landed = Set.identity();

  /// Silent re-seeks per skipped segment; capped so a player that cannot
  /// seek past the end does not loop.
  final Map<SponsorSegment, int> _retries = Map.identity();

  static const Duration _margin = Duration(seconds: 1);
  static const int _maxRetries = 2;

  /// Undone by the user: left alone for the rest of this play.
  final Set<SponsorSegment> _suppressed = Set.identity();

  /// Every automatic skip.
  Stream<SkipEvent> get skips => _skips.stream;

  /// Segments of the current item whose category is switched on.
  List<SponsorSegment> get segments {
    final prefs = _prefs();
    return [
      for (final s in _all)
        if (prefs.categoryOn(s.category)) s,
    ];
  }

  /// The highlight (`poi_highlight`), if there is one and it is on.
  SponsorSegment? get highlight {
    for (final s in segments) {
      if (s.action == SegmentAction.poi) return s;
    }
    return null;
  }

  /// Label-only information at [at]: whole-video labels, then the chapter.
  List<String> labelsAt(Duration at) {
    final on = segments;
    return [
      for (final s in on)
        if (s.action == SegmentAction.full) s.category.label,
      for (final s in on)
        if (s.action == SegmentAction.chapter && s.contains(at))
          s.description ?? s.category.label,
    ];
  }

  /// Seeks to the highlight.
  Future<void> jumpToHighlight() async {
    final h = highlight;
    if (h != null) await _handler.seek(h.start);
  }

  /// Undoes [event]: back to the segment start, and it stays unskipped for
  /// the rest of this play.
  Future<void> undo(SkipEvent event) async {
    _suppressed.add(event.segment);
    await _handler.seek(event.segment.start);
  }

  /// Segments that arrived while the item resolved apply at once when it
  /// has opened, without waiting for the next position tick.
  void _onResolved() {
    final resolving = _handler.resolving;
    if (_wasResolving && !resolving) _onPosition(_handler.position);
    _wasResolving = resolving;
  }

  void _onItem() {
    final item = _handler.currentItem;
    if (identical(item, _item)) return;
    _item = item;
    _token++;
    _asked = false;
    _all = const [];
    _inside.clear();
    _landed.clear();
    _retries.clear();
    _suppressed.clear();
    _setMuted(false);
    notifyListeners();
    _maybeAsk();
  }

  void _maybeAsk() {
    final id = _item?.sponsorVideoId;
    if (_asked || id == null || !_enabled || !_prefs().sponsorblock) return;
    _asked = true;
    unawaited(_ask(id, _token));
  }

  Future<void> _ask(String id, int token) async {
    final List<SponsorSegment> found;
    try {
      found = await _backend.sponsorSegments(id);
    } on Object {
      return; // offline / no YouTube: play on without segments
    }
    if (token != _token) return;
    _all = found;
    notifyListeners();
    _onPosition(_handler.position);
  }

  void _onPosition(Duration at) {
    _maybeAsk();
    // While the new item resolves, the previous source keeps playing: its
    // playhead says nothing about the new item's segments.
    if (_handler.resolving) return;
    var mute = false;
    for (final s in segments) {
      if (!s.category.autoSkip || _suppressed.contains(s)) continue;
      final inside = s.contains(at);
      if (s.action == SegmentAction.mute) {
        mute = mute || inside;
      } else if (s.action != SegmentAction.skip) {
        continue;
      } else if (inside) {
        _skipFrom(s);
      } else if (at >= s.end + _margin || at < s.start - _margin) {
        _forget(s);
      } else if (at >= s.end && _inside.contains(s)) {
        _landed.add(s);
      }
    }
    _setMuted(mute);
  }

  /// The playhead is inside skip segment [s]: skip it (and every skip
  /// segment overlapping it) with one seek and one notice.
  void _skipFrom(SponsorSegment s) {
    if (!_inside.contains(s)) {
      final chain = _chain(s);
      _inside.addAll(chain.segments);
      unawaited(_handler.seek(chain.end));
      _skips.add(SkipEvent(s));
    } else if (_landed.remove(s)) {
      // The seek landed short of the end: seek again, quietly, a few times.
      final tries = _retries[s] = (_retries[s] ?? 0) + 1;
      if (tries <= _maxRetries) unawaited(_handler.seek(_chain(s).end));
    }
  }

  /// [s] plus the skip segments that overlap it, transitively, and where
  /// the last of them ends.
  ({Set<SponsorSegment> segments, Duration end}) _chain(SponsorSegment s) {
    final found = Set<SponsorSegment>.identity()..add(s);
    var end = s.end;
    var grew = true;
    while (grew) {
      grew = false;
      for (final o in segments) {
        if (o.action != SegmentAction.skip || !o.category.autoSkip) continue;
        if (_suppressed.contains(o) || found.contains(o)) continue;
        if (o.start <= end && o.end > end) {
          found.add(o);
          end = o.end;
          grew = true;
        }
      }
    }
    return (segments: found, end: end);
  }

  void _forget(SponsorSegment s) {
    _inside.remove(s);
    _landed.remove(s);
    _retries.remove(s);
  }

  void _setMuted(bool mute) {
    if (mute == _muted) return;
    _muted = mute;
    unawaited(_handler.setVolume(mute ? 0 : 1));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_skips.close());
    super.dispose();
  }
}
