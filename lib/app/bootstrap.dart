import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck/app/auto_download.dart';
import 'package:tunedeck/app/queue_store.dart';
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
  LocalCopyFor? localCopyFor,
  SponsorPrefs? sponsorPrefs,
  LatencySink? latency,
  QueueStore? store,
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
  final settings = SettingsController(backend);
  await settings.load();
  final downloads = DownloadsController(backend);
  final library = LocalLibrary(backend, downloads);
  final queue = BackendQueueStore(backend);
  final player = await startPlayer(
    backend,
    localUrlFor: host.localUrlFor,
    youtubeAvailable: youtube,
    localCopyFor: localCopyFor(library),
    sponsorPrefs: () => settings.value,
    latency: host.latency,
    store: queue,
  );
  await restoreSavedQueue(player, backend, queue, youtube: youtube);
  // Lives as long as the app (one player, one downloads controller).
  AutoDownloader(
    player: player,
    downloads: downloads,
    library: library,
    settings: settings,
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
    downloads: downloads,
    settings: settings,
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
  LocalCopyFor? localCopyFor,
  SponsorPrefs? sponsorPrefs,
  LatencySink? latency,
  QueueStore? store,
}) {
  // coverage:ignore-line -- needs the platform audio service
  return initPlayer(
    backend,
    localUrlFor: localUrlFor,
    youtubeAvailable: youtubeAvailable,
    localCopyFor: localCopyFor,
    sponsorPrefs: sponsorPrefs,
    latency: latency,
    store: store,
  );
}
