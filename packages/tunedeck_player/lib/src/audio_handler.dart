/// The audio_service handler: queue, controls, lazy resolve and retry.
library;

import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart' show PlayerException;
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_covers/tunedeck_covers.dart';
import 'package:tunedeck_player/src/ai_dub_tracker.dart';
import 'package:tunedeck_player/src/audio_engine.dart';
import 'package:tunedeck_player/src/history_tracker.dart';
import 'package:tunedeck_player/src/latency.dart';
import 'package:tunedeck_player/src/play_order.dart';
import 'package:tunedeck_player/src/playback_state.dart';
import 'package:tunedeck_player/src/queue_item.dart';
import 'package:tunedeck_player/src/queue_model.dart';
import 'package:tunedeck_player/src/queue_snapshot.dart';
import 'package:tunedeck_player/src/resume_policy.dart';
import 'package:tunedeck_player/src/source_resolver.dart';

part 'handler_core.dart';
part 'handler_cover.dart';
part 'handler_extras.dart';
part 'handler_focus.dart';
part 'handler_open.dart';
part 'handler_persist.dart';
part 'handler_queue.dart';
part 'handler_radio.dart';
part 'handler_recover.dart';
part 'handler_resume.dart';

/// "Previous" restarts the track instead when past this point.
const Duration _restartWindow = Duration(seconds: 3);
const Duration _skipStep = Duration(seconds: 5);

/// Fast-forward never lands closer to the end than this: the engine plays
/// the last stretch and the item finishes through natural completion.
const Duration fastForwardMargin = Duration(milliseconds: 300);

/// Plays a queue of [QueueItem]s through one [AudioEngine] source at a time.
class TunedeckAudioHandler extends _HandlerCore
    with
        _AutoExtend,
        _Persistence,
        _QueueEditing,
        _Resume,
        _Opening,
        _Focus,
        _Recovery {
  /// Creates the handler; [random] seeds shuffle in tests. With a `store`
  /// the queue is saved `saveDelay` after each change and on every pause.
  new(
    super.backend,
    super.engine, {
    required super.localUrlFor,
    super.localCopyFor,
    super.downloadAhead,
    super.latency,
    super.random,
    super.historyThreshold,
    this._store,
    this._saveDelay = const Duration(milliseconds: 500),
  });

  @override
  final QueueStore? _store;

  @override
  final Duration _saveDelay;

  /// Replaces the queue and starts at [start]. An [extender] makes it an
  /// auto-extending queue (radio) tagged [radioTag]; without one any
  /// running radio ends.
  Future<void> setItems(
    List<QueueItem> items, {
    int start = 0,
    bool play = true,
    QueueExtender? extender,
    String? radioTag,
  }) {
    _setExtender(extender, radioTag);
    return _replace(items, start: start, play: play);
  }

  @override
  Future<void> play() async {
    _resumeOnFocus = false;
    final index = _index;
    if (index == null) return;
    if (_held case final Duration at) {
      return await _load(index, play: true, at: at);
    }
    if (_engineState == EngineState.completed) {
      await _engine.seek(Duration.zero);
    }
    unawaited(_engine.play());
  }

  @override
  Future<void> pause() {
    _resumeOnFocus = false;
    return _engine.pause();
  }

  /// Furthest point any seek may land: [fastForwardMargin] before the end,
  /// so the engine plays the last stretch and completes the item itself (a
  /// seek onto the very end can leave it stuck there, never completing).
  /// `null` while the length is unknown (resolving, live).
  Duration? get _seekLimit {
    final length = _loaded?.length;
    if (length == null || length <= Duration.zero) return null;
    final last = length - fastForwardMargin;
    return last < Duration.zero ? Duration.zero : last;
  }

  /// Every seek (notification seek bar, artwork gestures, sponsor skips,
  /// fast-forward) stops at [_seekLimit], and is saved once seeking settles.
  @override
  Future<void> seek(Duration position) async {
    final limit = _seekLimit;
    final to = limit != null && position > limit ? limit : position;
    _seeked(to); // first: a tick at the new spot must not save it as well
    await _engine.seek(to);
    _broadcast();
  }

  /// Output volume (SponsorBlock mute segments).
  Future<void> setVolume(double volume) => _engine.setVolume(volume);

  /// A track row is on screen: warm its stream (fast path, rate-limited).
  void trackShown(Track track) => _resolver.hint(track);

  /// Items that just started streaming an AI dub (once per playback start).
  Stream<QueueItem> get aiDubs => _dubs.events;

  /// Whether [item] plays (or last played) an AI-dubbed audio track.
  bool isAiDub(QueueItem item) => _dubs.isAiDub(item);

  /// The URI [item] was last resolved to.
  Uri? resolvedUri(QueueItem item) => _resolver.resolvedUri(item);

  /// +5 s, clamped to [fastForwardMargin] before the end (notification,
  /// headset, any caller). It never seeks past the end itself: the engine's
  /// own `completed` is the one place an item finishes. Unknown length
  /// (resolving, live): plain step.
  @override
  Future<void> fastForward() async {
    final pos = _engine.position;
    var to = pos + _skipStep;
    if (_seekLimit case final last?) {
      if (to > last) to = last;
      if (to <= pos) return; // already inside the margin: never jump back
    }
    await seek(to);
  }

  @override
  Future<void> rewind() {
    final p = _engine.position - _skipStep;
    return seek(p < Duration.zero ? Duration.zero : p);
  }

  @override
  Future<void> skipToNext() async {
    final next = _order.next(wrap: _repeat != AudioServiceRepeatMode.none);
    if (next != null) await _load(next, play: true);
  }

  @override
  Future<void> skipToPrevious() async {
    final prev = _engine.position > _restartWindow
        ? null
        : _order.previous(wrap: _repeat != AudioServiceRepeatMode.none);
    if (prev == null) return await seek(Duration.zero);
    await _load(prev, play: true);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _items.length) return;
    await _load(index, play: true);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    _shuffle = shuffleMode;
    _q.setShuffle(on: shuffleMode != AudioServiceShuffleMode.none);
    if (_ready) _prefetchNext();
    _broadcast();
    _maybeExtend();
    _persistSoon();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeat = repeatMode;
    if (_ready) _prefetchNext();
    _broadcast();
  }

  @override
  Future<void> stop() async {
    _resumeOnFocus = false;
    _token++;
    _loading = false;
    await _engine.stop();
    _broadcast();
  }

  @override
  Future<void> onTaskRemoved() => stop();
}
