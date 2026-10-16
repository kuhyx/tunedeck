/// The one call the app makes in `main()`.
library;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/audio_engine.dart';
import 'package:tunedeck_player/src/audio_handler.dart';
import 'package:tunedeck_player/src/just_audio_engine.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/source_resolver.dart';

/// Signature of `AudioService.init`, injectable for tests.
typedef AudioServiceInit = Future<TunedeckAudioHandler> Function({
  required TunedeckAudioHandler Function() builder,
  AudioServiceConfig? config,
});

/// Media-notification / foreground-service settings.
///
/// The notification is dismissible while paused (`ongoing: false`, the
/// service leaves the foreground on pause) — audio_service asserts that
/// `ongoing: true` is only used together with `stopForegroundOnPause: true`.
const AudioServiceConfig kTunedeckAudioConfig = AudioServiceConfig(
  androidNotificationChannelId: 'com.kuhy.tunedeck.playback',
  androidNotificationChannelName: 'Playback',
  androidNotificationChannelDescription: 'Now playing controls',
);

/// Declares tunedeck as a music player (ducking, interruptions, headsets).
Future<void> configureMusicSession() async {
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
}

/// Starts audio_service and returns the controller the UI listens to.
///
/// [youtubeAvailable] defaults to `backend.capabilities()`; a failing
/// capabilities call is treated as "no YouTube".
Future<PlayerController> initPlayer(
  Backend backend, {
  required LocalUrlFor localUrlFor,
  bool? youtubeAvailable,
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
    ),
    config: kTunedeckAudioConfig,
  );
  return PlayerController(handler, backend, youtubeAvailable: youtube);
}

Future<bool> _youtube(Backend backend) async {
  try {
    return (await backend.capabilities()).youtubeAvailable;
  } on BackendException {
    return false;
  }
}
