import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck/app/auto_download.dart';
import 'package:tunedeck/app/queue_store.dart';
import 'package:tunedeck/app/selftest.dart';
import 'package:tunedeck/host/host.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// Signature of `initPlayer`, injectable for tests.
typedef PlayerInit = Future<PlayerController> Function(
  Backend backend, {
  required LocalUrlFor localUrlFor,
  bool? youtubeAvailable,
  LocalCopyFor? localCopyFor,
  DownloadAhead? downloadAhead,
  SponsorPrefs? sponsorPrefs,
  LatencySink? latency,
  QueueStore? store,
});

/// Builds the services once and returns the root widget.
///
/// `capabilities` decides the YouTube tabs; a core that cannot answer it is
/// treated as "no YouTube" so the app still opens on podcasts and files.
/// Every failed core call is logged to [diagnostics] (default: the
/// installed `Diagnostics.instance`).
Future<Widget> bootstrap(
  Host host, {
  PlayerInit startPlayer = _initPlayer,
  bool selfTest = kDebugMode,
  Diagnostics? diagnostics,
}) async {
  final diag = diagnostics ?? Diagnostics.instance;
  final backend = JsonBackend(
    LoggingTransport(host.transport, diagnostics: diag),
  );
  if (diag case final MemoryDiagnostics m) {
    m.ytdlpVersion = backend.ytdlpVersion;
  }
  final youtube = await _youtubeAvailable(backend);
  final settings = SettingsController(backend);
  await settings.load();
  final downloads = DownloadsController(backend);
  final library = LocalLibrary(backend, downloads);
  // Lives as long as the app (one player, one downloads controller).
  final auto = AutoDownloader(
    downloads: downloads,
    library: library,
    settings: settings,
    youtubeAvailable: youtube,
  );
  final queue = BackendQueueStore(backend);
  final player = await startPlayer(
    backend,
    localUrlFor: host.localUrlFor,
    youtubeAvailable: youtube,
    localCopyFor: localCopyFor(library),
    downloadAhead: youtube ? auto.ahead : null,
    sponsorPrefs: () => settings.value,
    latency: host.latency,
    store: queue,
  );
  await restoreSavedQueue(player, backend, queue, youtube: youtube);
  auto.follow(player);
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
    signIn: youtube ? host.signIn : null,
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
  DownloadAhead? downloadAhead,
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
    downloadAhead: downloadAhead,
    sponsorPrefs: sponsorPrefs,
    latency: latency,
    store: store,
  );
}
