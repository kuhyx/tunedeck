/// The audio_service handler: queue, controls, lazy resolve and retry.
library;

import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/ai_dub_tracker.dart';
import 'package:tunedeck_player/src/audio_engine.dart';
import 'package:tunedeck_player/src/history_tracker.dart';
import 'package:tunedeck_player/src/latency.dart';
import 'package:tunedeck_player/src/play_order.dart';
import 'package:tunedeck_player/src/playback_state.dart';
import 'package:tunedeck_player/src/queue_item.dart';
import 'package:tunedeck_player/src/source_resolver.dart';

part 'handler_core.dart';
part 'handler_extras.dart';

/// "Previous" restarts the track instead when past this point.
const Duration _restartWindow = Duration(seconds: 3);
const Duration _skipStep = Duration(seconds: 10);

/// Plays a queue of [QueueItem]s through one [AudioEngine] source at a time.
class TunedeckAudioHandler extends _HandlerCore {
  /// Creates the handler; [random] seeds shuffle in tests.
  new(
    super.backend,
    super.engine, {
    required super.localUrlFor,
    super.localCopyFor,
    super.latency,
    super.random,
    super.historyThreshold,
  });

  /// Replaces the queue and starts at [start].
  Future<void> setItems(
    List<QueueItem> items, {
    int start = 0,
    bool play = true,
  }) async {
    _items = List.of(items);
    queue.add([for (final i in _items) i.toMediaItem()]);
    _failStreak = 0;
    if (_items.isEmpty) return await stop();
    _order.reset(_items.length, start);
    await _load(start, play: play);
  }

  /// Appends [more] to the end of the queue without interrupting playback.
  Future<void> addItems(List<QueueItem> more) async {
    if (_items.isEmpty) return await setItems(more);
    _items.addAll(more);
    _order.append(more.length);
    queue.add([for (final i in _items) i.toMediaItem()]);
    if (_ready) _prefetchNext();
  }

  @override
  Future<void> play() async {
    if (_index == null) return;
    if (_engineState == EngineState.completed) {
      await _engine.seek(Duration.zero);
    }
    unawaited(_engine.play());
  }

  @override
  Future<void> pause() => _engine.pause();

  @override
  Future<void> seek(Duration position) async {
    await _engine.seek(position);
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

  @override
  Future<void> fastForward() => seek(_engine.position + _skipStep);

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
    _order.setShuffle(on: shuffleMode != AudioServiceShuffleMode.none);
    if (_ready) _prefetchNext();
    _broadcast();
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeat = repeatMode;
    if (_ready) _prefetchNext();
    _broadcast();
  }

  @override
  Future<void> stop() async {
    _token++;
    _loading = false;
    await _engine.stop();
    _broadcast();
  }

  @override
  Future<void> onTaskRemoved() => stop();
}
