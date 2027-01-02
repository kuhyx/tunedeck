import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck/app/ai_dub_notices.dart';
import 'package:tunedeck/app/launch_audit.dart';
import 'package:tunedeck/app/radio.dart';
import 'package:tunedeck/app/shell.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// Root widget: one theme, one player, one downloads controller.
class TunedeckApp extends StatelessWidget {
  /// Wires the app around already-initialised services.
  const new({
    required this.backend,
    required this.player,
    required this.downloads,
    required this.youtubeAvailable,
    this.settings,
    this.cookieReader,
    this.signIn,
    this.navigatorKey,
    super.key,
  });

  /// Root navigator key (the debug self-test opens routes through it).
  final GlobalKey<NavigatorState>? navigatorKey;

  /// The core, over whichever transport this platform uses.
  final Backend backend;

  /// The single playback controller (audio_service handler inside).
  final PlayerController player;

  /// Shared by Podcasts and Downloads so progress survives tab switches.
  final DownloadsController downloads;

  /// App settings (SponsorBlock, auto-download) for Settings / Downloads.
  final SettingsController? settings;

  /// Hides every YouTube surface when false (a PC that blocks it).
  final bool youtubeAvailable;

  /// Reads the login WebView's cookies; null where there is no login.
  final CookieReader? cookieReader;

  /// Login in a window of its own (the PC); null where there is none.
  final WindowSignIn? signIn;

  Future<DownloadJob> _download(Track track) async =>
      (await downloads.startTrack(track.videoId, title: track.title)).job;

  Future<void> _playNext(Track track) =>
      player.insertNext([YoutubeItem(track)]);

  Future<void> _addToQueue(Track track) => player.enqueue([YoutubeItem(track)]);

  Future<void> _startRadio(BuildContext context, Track track) =>
      startRadioWithFeedback(context, player, backend, track);

  @override
  Widget build(BuildContext context) => TrackDownloader(
    // Both above MaterialApp so action sheets and pushed routes see them.
    start: _download,
    child: QueueActions(
      playNext: _playNext,
      addToQueue: _addToQueue,
      startRadio: youtubeAvailable ? _startRadio : null,
      child: _app(),
    ),
  );

  Widget _app() => MaterialApp(
    navigatorKey: navigatorKey,
    title: 'tunedeck',
    theme: buildLightTheme(),
    darkTheme: buildDarkTheme(),
    // Above every route, below the ScaffoldMessenger MaterialApp provides.
    builder: (context, child) => TrackShownScope(
      // Any TrackTile on any route warms its stream (a tap then starts fast).
      onShown: player.trackShown,
      child: SponsorSkipSnackbars(
        controller: player,
        child: AiDubNotices(
          player: player,
          downloads: downloads,
          child: youtubeAvailable
              ? LaunchAudit(
                  backend: backend,
                  child: ClearFocus(child: child!),
                )
              : ClearFocus(child: child!),
        ),
      ),
    ),
    home: AppShell(
      backend: backend,
      player: player,
      downloads: downloads,
      settings: settings,
      youtubeAvailable: youtubeAvailable,
      cookieReader: cookieReader,
      signIn: signIn,
    ),
  );
}
