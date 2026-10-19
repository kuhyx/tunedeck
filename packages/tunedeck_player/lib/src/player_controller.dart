/// The ChangeNotifier the UI listens to.
library;

import 'dart:async';

import 'package:audio_service/audio_service.dart' hide Rating;
import 'package:flutter/foundation.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/audio_handler.dart';
import 'package:tunedeck_player/src/queue_item.dart';
import 'package:tunedeck_player/src/queue_model.dart';
import 'package:tunedeck_player/src/queue_snapshot.dart';
import 'package:tunedeck_player/src/source_resolver.dart';
import 'package:tunedeck_player/src/sponsor_skipper.dart';

/// UI-facing view of the [TunedeckAudioHandler].
///
/// Notifies on track / queue / play-state changes only. The playhead ticks
/// on [position] so a seek bar does not rebuild the whole screen.
class PlayerController extends ChangeNotifier {
  /// Wraps [handler]; [youtubeAvailable] false hides likes (desktop host).
  /// [sponsorPrefs] reads the SponsorBlock switches (default: all on).
  new(
    this.handler,
    this._backend, {
    this.youtubeAvailable = true,
    SponsorPrefs? sponsorPrefs,
  }) {
    sponsor = SponsorSkipper(
      handler,
      _backend,
      sponsorPrefs ?? () => AppSettings.defaults,
      enabled: youtubeAvailable,
    );
    _subs = [
      handler.mediaItem.listen((_) => notifyListeners()),
      handler.queue.listen((_) => notifyListeners()),
      handler.playbackState.listen(_onState),
      handler.positionStream.listen((p) => position.value = p),
      handler.aiDubs.listen((_) => notifyListeners()),
      handler.radioActiveStream.listen((_) => notifyListeners()),
    ];
  }

  /// The underlying audio_service handler.
  final TunedeckAudioHandler handler;
  final Backend _backend;

  /// Whether YouTube features (likes) are offered.
  final bool youtubeAvailable;

  /// SponsorBlock for the playing item (skips, marks, highlight).
  late final SponsorSkipper sponsor;

  /// Playhead, updated on every engine tick.
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);

  late final List<StreamSubscription<Object?>> _subs;
  final Map<String, bool> _likes = {};
  PlaybackState _seen = PlaybackState();

  PlaybackState get _state => handler.playbackState.value;

  void _onState(PlaybackState s) {
    final changed =
        s.playing != _seen.playing ||
        s.processingState != _seen.processingState ||
        s.queueIndex != _seen.queueIndex ||
        s.shuffleMode != _seen.shuffleMode ||
        s.repeatMode != _seen.repeatMode;
    _seen = s;
    if (changed) notifyListeners();
  }

  /// Failures to show (e.g. via `showError`).
  Stream<PlayerError> get errors => handler.errors;

  /// Items that just started streaming an AI dub (toast once per start).
  Stream<QueueItem> get aiDubs => handler.aiDubs;

  /// Whether [item] plays an AI-dubbed audio track ("AI dub" badge).
  bool isAiDub(QueueItem item) => handler.isAiDub(item);

  /// The item playing now.
  QueueItem? get current => handler.currentItem;

  /// The whole queue, natural order.
  List<QueueItem> get items => handler.items;

  /// The queue in play order (what plays next), with unique entry ids.
  List<QueueEntry> get entries => handler.entries;

  /// Natural indices in play order.
  List<int> get playOrder => handler.playOrder;

  /// Whether an auto-extending queue (radio) runs.
  bool get radioActive => handler.radioActive;

  /// [radioActive] changes.
  Stream<bool> get radioActiveStream => handler.radioActiveStream;

  /// The radio's opaque tag (the app's radio playlist id).
  String? get radioTag => handler.radioTag;

  /// Index of [current] in [items].
  int? get index => _state.queueIndex;

  /// Whether audio is playing.
  bool get playing => _state.playing;

  /// Whether a source is being resolved / buffered.
  bool get busy =>
      _state.processingState == AudioProcessingState.loading ||
      _state.processingState == AudioProcessingState.buffering;

  /// Length of [current], once known.
  Duration? get duration => handler.mediaItem.value?.duration;

  /// Whether shuffle is on.
  bool get shuffle => _state.shuffleMode != AudioServiceShuffleMode.none;

  /// Repeat mode.
  AudioServiceRepeatMode get repeat => _state.repeatMode;

  /// Whether [current] can be liked (YouTube item on a YouTube host).
  bool get canLike => youtubeAvailable && current is YoutubeItem;

  /// Like state of [current].
  bool get liked => switch (current) {
    YoutubeItem(:final track) => _likes[track.videoId] ?? track.liked ?? false,
    _ => false,
  };

  /// Replaces the queue and plays from [start]; an [extender] keeps it
  /// going (radio, tagged [radioTag]), without one a running radio ends.
  Future<void> playItems(
    List<QueueItem> items, {
    int start = 0,
    QueueExtender? extender,
    String? radioTag,
  }) => handler.setItems(
    items,
    start: start,
    extender: extender,
    radioTag: radioTag,
  );

  /// Restores a saved queue, paused (see `TunedeckAudioHandler.restore`).
  Future<void> restore(QueueSnapshot snapshot, {QueueExtender? extender}) =>
      handler.restore(snapshot, extender: extender);

  /// A track row became visible: lets the player warm its stream so a tap
  /// starts quickly. Cheap and safe to call for every row.
  void trackShown(Track track) => handler.trackShown(track);

  /// Appends to the queue ("Add to queue").
  Future<void> enqueue(List<QueueItem> items) => handler.addItems(items);

  /// "Play next": [items] play right after the current one.
  Future<void> insertNext(List<QueueItem> items) => handler.insertNext(items);

  /// Moves the entry at play position [from] (in [entries]) to [to].
  Future<void> moveItem(int from, int to) => handler.moveItem(from, to);

  /// Removes the entry at play position [position] (in [entries]).
  Future<void> removeAt(int position) => handler.removeAt(position);

  /// Play / pause.
  Future<void> togglePlay() => playing ? handler.pause() : handler.play();

  /// Moves the playhead.
  Future<void> seek(Duration to) => handler.seek(to);

  /// Next item.
  Future<void> next() => handler.skipToNext();

  /// Previous item (or restart).
  Future<void> previous() => handler.skipToPrevious();

  /// Plays queue entry [i].
  Future<void> jumpTo(int i) => handler.skipToQueueItem(i);

  /// Shuffle on/off.
  Future<void> toggleShuffle() => handler.setShuffleMode(
    shuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all,
  );

  /// Cycles repeat off -> all -> one -> off.
  Future<void> cycleRepeat() => handler.setRepeatMode(switch (repeat) {
    AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
    AudioServiceRepeatMode.all ||
    AudioServiceRepeatMode.group => AudioServiceRepeatMode.one,
    AudioServiceRepeatMode.one => AudioServiceRepeatMode.none,
  });

  /// Likes / un-likes [current] optimistically; reverts and rethrows the
  /// [BackendException] when the core refuses.
  Future<void> toggleLike() async {
    final item = current;
    if (item is! YoutubeItem || !canLike) return;
    final id = item.videoId;
    final was = liked;
    _likes[id] = !was;
    notifyListeners();
    try {
      await _backend.rateSong(id, was ? Rating.indifferent : Rating.like);
    } on BackendException {
      _likes[id] = was;
      notifyListeners();
      rethrow;
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    position.dispose();
    sponsor.dispose();
    super.dispose();
  }
}
