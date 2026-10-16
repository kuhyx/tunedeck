import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck/app/selftest.dart';
import 'package:tunedeck/host/host.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// Signature of `initPlayer`, injectable for tests.
typedef PlayerInit = Future<PlayerController> Function(
  Backend backend, {
  required LocalUrlFor localUrlFor,
  bool? youtubeAvailable,
});

/// Builds the services once and returns the root widget.
///
/// `capabilities` decides the YouTube tabs; a core that cannot answer it is
/// treated as "no YouTube" so the app still opens on podcasts and files.
Future<Widget> bootstrap(
  Host host, {
  PlayerInit startPlayer = _initPlayer,
  bool selfTest = kDebugMode,
}) async {
  final backend = JsonBackend(host.transport);
  final youtube = await _youtubeAvailable(backend);
  final player = await startPlayer(
    backend,
    localUrlFor: host.localUrlFor,
    youtubeAvailable: youtube,
  );
  final navigatorKey = GlobalKey<NavigatorState>();
  final cookieReader = youtube ? host.cookieReader : null;
  if (selfTest) {
    SelfTestChannel(
      player,
      backend,
      navigatorKey: navigatorKey,
      cookieReader: cookieReader,
    ).attach();
  }
  return TunedeckApp(
    navigatorKey: navigatorKey,
    backend: backend,
    player: player,
    downloads: DownloadsController(backend),
    youtubeAvailable: youtube,
    cookieReader: cookieReader,
  );
}

Future<bool> _youtubeAvailable(Backend backend) async {
  try {
    return (await backend.capabilities()).youtubeAvailable;
  } on BackendException {
    return false;
  }
}

// The real audio_service start-up; tests inject a fake engine instead.
// coverage:ignore-line -- needs the platform audio service
Future<PlayerController> _initPlayer(
  Backend backend, {
  required LocalUrlFor localUrlFor,
  bool? youtubeAvailable,
}) {
  // coverage:ignore-line -- needs the platform audio service
  return initPlayer(
    backend,
    localUrlFor: localUrlFor,
    youtubeAvailable: youtubeAvailable,
  );
}
