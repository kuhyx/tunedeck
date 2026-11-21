import 'package:design_system/design_system.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck/app/ai_dub_notices.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

/// One bottom-navigation destination and the page behind it.
///
/// textgate: the bar shows icons only; [semanticLabel] is read by screen
/// readers and never painted.
typedef AppTab = ({String semanticLabel, IconData icon, Widget page});

/// Everything a tab page needs from the app.
class TabDeps {
  /// Bundles the services and callbacks every page is wired to.
  const new({
    required this.backend,
    required this.downloads,
    required this.onPlayTracks,
    required this.onPlayEpisode,
    required this.onPlayLocal,
    required this.onLogin,
    this.settings,
  });

  /// App settings (SponsorBlock section, "Download everything I play").
  final SettingsController? settings;

  /// The core.
  final Backend backend;

  /// The one root DownloadsController.
  final DownloadsController downloads;

  /// Library / search -> player.
  final PlayTracks onPlayTracks;

  /// Podcasts -> player.
  final PlayEpisode onPlayEpisode;

  /// Downloads -> player.
  final PlayLocal onPlayLocal;

  /// Opens the login screen; completes when it closes.
  final Future<void> Function() onLogin;
}

/// Home / Search / Library (YouTube only), Podcasts, Downloads, Settings.
///
/// Where YouTube is unavailable (desktop) its three tabs are not built at
/// all, rather than shown and failing: nothing on that host can serve them.
List<AppTab> buildTabs(TabDeps d, {required bool youtubeAvailable}) {
  void login() => d.onLogin();
  return [
    if (youtubeAvailable) ...[
      (
        semanticLabel: 'Home',
        icon: Icons.home_outlined,
        page: HomeScreen(
          backend: d.backend,
          onPlayTracks: d.onPlayTracks,
          onLogin: login,
        ),
      ),
      (
        semanticLabel: 'Search',
        icon: Icons.search,
        page: SearchScreen(
          backend: d.backend,
          onPlayTracks: d.onPlayTracks,
          onLogin: login,
        ),
      ),
      (
        semanticLabel: 'Library',
        icon: Icons.library_music_outlined,
        page: LibraryScreen(
          backend: d.backend,
          onPlayTracks: d.onPlayTracks,
          onLogin: login,
        ),
      ),
    ],
    (
      semanticLabel: 'Podcasts',
      icon: Icons.podcasts,
      page: PodcastsScreen(
        backend: d.backend,
        downloads: d.downloads,
        onPlayEpisode: d.onPlayEpisode,
      ),
    ),
    (
      semanticLabel: 'Downloads',
      icon: Icons.download_done,
      page: DownloadsScreen(
        backend: d.backend,
        downloads: d.downloads,
        settings: d.settings,
        onPlayLocal: d.onPlayLocal,
        trackBadge: aiDubBadgeFor,
      ),
    ),
    (
      semanticLabel: 'Settings',
      icon: Icons.settings_outlined,
      page: SettingsScreen(
        backend: d.backend,
        settings: d.settings,
        onLogin: d.onLogin,
        extraTiles: const [
          LogUploadTile(),
          // A plain snapshot (logs, device, build) when nothing is on screen.
          Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: Align(
              alignment: Alignment.centerLeft,
              child: CopyDiagnosticsButton(where: 'settings'),
            ),
          ),
          // kuhy's credit closes the list; its panel opens above the logo.
          Padding(
            padding: EdgeInsets.all(AppSpacing.sm),
            child: Align(
              alignment: Alignment.centerLeft,
              child: KuhyCredit(alignStart: true),
            ),
          ),
        ],
      ),
    ),
  ];
}
