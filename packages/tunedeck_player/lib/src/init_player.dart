/// The one call the app makes in `main()`.
library;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/audio_engine.dart';
import 'package:tunedeck_player/src/audio_handler.dart';
import 'package:tunedeck_player/src/just_audio_engine.dart';
import 'package:tunedeck_player/src/latency.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/queue_snapshot.dart';
import 'package:tunedeck_player/src/source_resolver.dart';
import 'package:tunedeck_player/src/sponsor_skipper.dart';

/// Signature of `AudioService.init`, injectable for tests.
typedef AudioServiceInit = Future<TunedeckAudioHandler> Function({
  required TunedeckAudioHandler Function() builder,
  AudioServiceConfig? config,
});

/// Media-notification / foreground-service settings.
///
/// The service stays in the foreground while paused
/// (`androidStopForegroundOnPause: false`): Android 12+ refuses to start a
/// foreground service from the background, so leaving it on pause makes a
/// later resume from the notification or headset throw
/// ForegroundServiceStartNotAllowedException. `ongoing` stays false
/// (audio_service only allows `ongoing: true` with stop-on-pause).
///
/// Android draws the small icon in one colour: the default, the launcher
/// icon, has a background and so shows as a plain square.
const AudioServiceConfig kTunedeckAudioConfig = AudioServiceConfig(
  androidNotificationChannelId: 'com.kuhy.tunedeck.playback',
  androidNotificationChannelName: 'Playback',
  androidNotificationChannelDescription: 'Now playing controls',
  androidNotificationIcon: 'drawable/ic_notification',
  androidStopForegroundOnPause: false,
);

/// Declares tunedeck as a music player (ducking, interruptions, headsets).
Future<void> configureMusicSession() async {
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
}

/// Starts audio_service and returns the controller the UI listens to.
///
/// [localCopyFor] finds downloads to play instead of streaming;
/// [downloadAhead] makes one of the next track;
/// [sponsorPrefs] reads the SponsorBlock switches; [latency] receives one
/// record per play (tap -> audible); [store] persists the queue.
/// [youtubeAvailable] defaults to `backend.capabilities()`; a failing
/// capabilities call is treated as "no YouTube".
Future<PlayerController> initPlayer(
  Backend backend, {
  required LocalUrlFor localUrlFor,
  bool? youtubeAvailable,
  LocalCopyFor? localCopyFor,
  DownloadAhead? downloadAhead,
  SponsorPrefs? sponsorPrefs,
  LatencySink? latency,
  QueueStore? store,
  AudioEngine Function()? engine,
  AudioServiceInit? init,
  Future<void> Function() configureSession = configureMusicSession,
}) async {
  await configureSession();
  final youtube = youtubeAvailable ?? await _youtube(backend);
  final handler = await (init ?? AudioService.init<TunedeckAudioHandler>)(
    builder: () => TunedeckAudioHandler(
      backend,
      engine?.call() ?? JustAudioEngine(),
      localUrlFor: localUrlFor,
      localCopyFor: localCopyFor,
      downloadAhead: downloadAhead,
      latency: latency,
      store: store,
    ),
    config: kTunedeckAudioConfig,
  );
  return PlayerController(
    handler,
    backend,
    youtubeAvailable: youtube,
    sponsorPrefs: sponsorPrefs,
  );
}

Future<bool> _youtube(Backend backend) async {
  try {
    return (await backend.capabilities()).youtubeAvailable;
  } on BackendException {
    return false;
  }
}
