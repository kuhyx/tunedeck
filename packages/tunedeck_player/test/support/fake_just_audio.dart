import 'dart:async';

import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';

/// In-memory just_audio platform: records loads, emits scripted events.
class FakeJustAudioPlatform extends JustAudioPlatform {
  /// The most recent player.
  late FakeAudioPlayerPlatform player;

  /// Every player created, in order.
  final List<FakeAudioPlayerPlatform> players = [];

  /// How much each player loads ahead at most, in order.
  final List<Duration?> maxBuffers = [];

  /// Ids of players disposed through the platform (not their own channel).
  final List<String> disposedIds = [];

  /// The next player created fails its first load with this.
  Object? nextPlayerFailsWith;

  /// The next player created finishes its loads only after this.
  Future<void>? nextPlayerWaitsFor;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    maxBuffers.add(
      request.audioLoadConfiguration?.androidLoadControl?.maxBufferDuration,
    );
    player = FakeAudioPlayerPlatform(request.id)
      ..failNextLoad = nextPlayerFailsWith
      ..loadsAfter = nextPlayerWaitsFor;
    nextPlayerFailsWith = null;
    nextPlayerWaitsFor = null;
    players.add(player);
    return player;
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(
    DisposePlayerRequest request,
  ) async {
    disposedIds.add(request.id);
    return DisposePlayerResponse();
  }

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
    DisposeAllPlayersRequest request,
  ) async => DisposeAllPlayersResponse();
}

/// One fake native player.
class FakeAudioPlayerPlatform extends AudioPlayerPlatform {
  /// Creates the player.
  FakeAudioPlayerPlatform(super.id);

  final _events = StreamController<PlaybackEventMessage>.broadcast();

  /// Loads seen, as `toMap().toString()` (contains uri + headers).
  final List<String> loads = [];

  /// The initial position of each load, in order.
  final List<Duration?> initialPositions = [];

  /// Calls seen (play / pause / seek / dispose).
  final List<String> calls = [];

  /// Throw this from the next load.
  Object? failNextLoad;

  /// Loads wait for this first.
  Future<void>? loadsAfter;

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  /// Emits a playback event.
  void emit(
    ProcessingStateMessage state, {
    Duration position = Duration.zero,
    int? errorCode,
  }) => _events.add(
    PlaybackEventMessage(
      processingState: state,
      updateTime: DateTime.now(),
      updatePosition: position,
      bufferedPosition: position,
      duration: const Duration(minutes: 2),
      icyMetadata: null,
      currentIndex: 0,
      androidAudioSessionId: null,
      errorCode: errorCode,
      errorMessage: errorCode == null ? null : 'HTTP $errorCode',
    ),
  );

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    loads.add(request.audioSourceMessage.toMap().toString());
    initialPositions.add(request.initialPosition);
    await loadsAfter;
    final fail = failNextLoad;
    failNextLoad = null;
    if (fail != null) throw fail;
    emit(ProcessingStateMessage.ready);
    return LoadResponse(duration: const Duration(minutes: 2));
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    calls.add('play');
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    calls.add('pause');
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    calls.add('seek ${request.position?.inSeconds}');
    return SeekResponse();
  }

  @override
  Future<DisposeResponse> dispose(DisposeRequest request) async {
    calls.add('dispose');
    await _events.close();
    return DisposeResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest r) async {
    calls.add('volume ${r.volume}');
    return SetVolumeResponse();
  }

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest r) async =>
      SetSpeedResponse();

  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest r) async =>
      SetPitchResponse();

  @override
  Future<SetSkipSilenceResponse> setSkipSilence(
    SetSkipSilenceRequest r,
  ) async => SetSkipSilenceResponse();

  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest r) async =>
      SetLoopModeResponse();

  @override
  Future<SetShuffleModeResponse> setShuffleMode(
    SetShuffleModeRequest r,
  ) async => SetShuffleModeResponse();

  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(
    SetShuffleOrderRequest r,
  ) async => SetShuffleOrderResponse();

  @override
  Future<SetAndroidAudioAttributesResponse> setAndroidAudioAttributes(
    SetAndroidAudioAttributesRequest r,
  ) async => SetAndroidAudioAttributesResponse();

  @override
  Future<SetAutomaticallyWaitsToMinimizeStallingResponse>
  setAutomaticallyWaitsToMinimizeStalling(
    SetAutomaticallyWaitsToMinimizeStallingRequest r,
  ) async => SetAutomaticallyWaitsToMinimizeStallingResponse();

  @override
  Future<SetCanUseNetworkResourcesForLiveStreamingWhilePausedResponse>
  setCanUseNetworkResourcesForLiveStreamingWhilePaused(
    SetCanUseNetworkResourcesForLiveStreamingWhilePausedRequest r,
  ) async => SetCanUseNetworkResourcesForLiveStreamingWhilePausedResponse();

  @override
  Future<SetPreferredPeakBitRateResponse> setPreferredPeakBitRate(
    SetPreferredPeakBitRateRequest r,
  ) async => SetPreferredPeakBitRateResponse();

  @override
  Future<SetAllowsExternalPlaybackResponse> setAllowsExternalPlayback(
    SetAllowsExternalPlaybackRequest r,
  ) async => SetAllowsExternalPlaybackResponse();
}
