/// Builds the audio_service [PlaybackState] the notification renders.
library;

import 'package:audio_service/audio_service.dart';
import 'package:tunedeck_player/src/audio_engine.dart';

/// System actions the notification / lock screen / headset may send.
const Set<MediaAction> kSystemActions = {
  MediaAction.seek,
  MediaAction.seekForward,
  MediaAction.seekBackward,
  MediaAction.skipToQueueItem,
  MediaAction.setShuffleMode,
  MediaAction.setRepeatMode,
};

AudioProcessingState _map(EngineState s) => switch (s) {
  EngineState.idle => AudioProcessingState.idle,
  EngineState.loading => AudioProcessingState.loading,
  EngineState.buffering => AudioProcessingState.buffering,
  EngineState.ready => AudioProcessingState.ready,
  EngineState.completed => AudioProcessingState.completed,
};

/// Snapshot for the notification: prev / rewind / play-pause / fast-forward
/// / next, with prev / play-pause / next in the compact view.
PlaybackState buildPlaybackState({
  required bool playing,
  required bool resolving,
  required EngineState engineState,
  required Duration position,
  required int? queueIndex,
  required AudioServiceShuffleMode shuffleMode,
  required AudioServiceRepeatMode repeatMode,
}) => PlaybackState(
  controls: [
    MediaControl.skipToPrevious,
    MediaControl.rewind,
    if (playing) MediaControl.pause else MediaControl.play,
    MediaControl.fastForward,
    MediaControl.skipToNext,
  ],
  systemActions: kSystemActions,
  androidCompactActionIndices: const [0, 2, 4],
  processingState: resolving ? AudioProcessingState.loading : _map(engineState),
  playing: playing,
  updatePosition: position,
  queueIndex: queueIndex,
  shuffleMode: shuffleMode,
  repeatMode: repeatMode,
);
