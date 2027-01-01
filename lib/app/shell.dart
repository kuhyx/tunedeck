import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tunedeck/app/radio.dart';
import 'package:tunedeck/app/tabs.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// Bottom navigation with the mini player docked above it.
class AppShell extends StatefulWidget {
  /// Creates the shell around the app's single services.
  const new({
    required this.backend,
    required this.player,
    required this.downloads,
    required this.youtubeAvailable,
    this.settings,
    this.cookieReader,
    this.signIn,
    this.loginWebView = googleWebView,
    super.key,
  });

  /// Builds the login WebView (tests swap in a fake).
  final LoginWebViewBuilder loginWebView;

  /// The core.
  final Backend backend;

  /// The one player.
  final PlayerController player;

  /// The one downloads controller.
  final DownloadsController downloads;

  /// App settings for Settings / Downloads.
  final SettingsController? settings;

  /// Whether the YouTube tabs exist on this host.
  final bool youtubeAvailable;

  /// Login cookie source (Android); login needs this or [signIn].
  final CookieReader? cookieReader;

  /// Login in a window of its own (the PC).
  final WindowSignIn? signIn;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  var _index = 0;
  // Bumped after a login so every tab reloads with the new account.
  var _generation = 0;
  // Known to be logged in (the PC asks before the first song).
  var _loggedIn = false;

  PlayerController get _player => widget.player;

  Future<void> _playTracks(List<Track> queue, int index) async {
    await _loginBeforePlay();
    await _player.playItems([
      for (final t in queue) YoutubeItem(t),
    ], start: index);
  }

  // YouTube plays nothing on the PC without a login, so the first song asks
  // for it. Going back from the login still tries the song.
  Future<void> _loginBeforePlay() async {
    if (widget.signIn == null || _loggedIn) return;
    try {
      _loggedIn = (await widget.backend.authStatus()).loggedIn;
    } on BackendException {
      return; // the player reports what is wrong
    }
    if (!_loggedIn && mounted) await _login();
  }

  void _playEpisode(Episode episode) =>
      _player.playItems([EpisodeItem(episode)]);

  void _playLocal(List<LocalTrack> queue, int index) =>
      _player.playItems([for (final t in queue) LocalItem(t)], start: index);

  Future<void> _login() async {
    final page = _loginPage();
    if (page == null) return;
    final loggedIn = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: page));
    if ((loggedIn ?? false) && mounted) {
      setState(() {
        _loggedIn = true;
        _generation++;
      });
    }
  }

  /// This host's login screen; null where there is no way to log in.
  WidgetBuilder? _loginPage() {
    if (widget.signIn case final signIn?) {
      return (_) => WindowLoginScreen(signIn: signIn);
    }
    final reader = widget.cookieReader;
    if (reader == null) return null;
    return (context) => LoginScreen(
      backend: widget.backend,
      cookieReader: reader,
      webViewBuilder: widget.loginWebView,
      onLoggedIn: (_) => Navigator.of(context).pop(true),
    );
  }

  // Pushed with the now-playing context: the artist page (or the picker
  // sheet) lands above now-playing, and back returns to it.
  void _openArtist(BuildContext context, Track track) => openTrackArtist(
    context,
    backend: widget.backend,
    track: track,
    onPlayTracks: _playTracks,
    onLogin: _login,
  );

  void _startRadio(BuildContext context, Track track) => unawaited(
    startRadioWithFeedback(context, _player, widget.backend, track),
  );

  // The queue in play order; items with no YouTube id are skipped (a
  // downloaded YouTube track keeps its id and is saved too).
  void _saveQueue(BuildContext context) {
    final items = [for (final e in _player.entries) e.item];
    final ids = [for (final i in items) ?i.sponsorVideoId];
    unawaited(
      saveTracksAsPlaylist(
        context,
        backend: widget.backend,
        videoIds: ids,
        skipped: items.length - ids.length,
        onLogin: _loginPage() == null ? null : () => unawaited(_login()),
      ),
    );
  }

  void _openNowPlaying() {
    final youtube = widget.youtubeAvailable;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NowPlayingScreen(
          controller: _player,
          onOpenArtist: _openArtist,
          onStartRadio: youtube ? _startRadio : null,
          onSaveQueue: youtube ? _saveQueue : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = buildTabs(
      TabDeps(
        backend: widget.backend,
        downloads: widget.downloads,
        settings: widget.settings,
        onPlayTracks: _playTracks,
        onPlayEpisode: _playEpisode,
        onPlayLocal: _playLocal,
        onLogin: _login,
      ),
      youtubeAvailable: widget.youtubeAvailable,
    );
    final index = _index.clamp(0, tabs.length - 1);
    return Scaffold(
      body: IndexedStack(
        key: ValueKey(_generation),
        index: index,
        children: [for (final t in tabs) t.page],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MiniPlayer(controller: _player, onOpen: _openNowPlaying),
          NavigationBar(
            // textgate: icons only. The label string is kept for screen
            // readers (alwaysHide fades it to zero) and doubles as the
            // one-word long-press tooltip, which is never painted otherwise.
            labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
            selectedIndex: index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (final t in tabs)
                NavigationDestination(
                  icon: Icon(t.icon),
                  label: t.semanticLabel,
                  tooltip: t.semanticLabel,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
