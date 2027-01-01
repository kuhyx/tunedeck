import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck/app/shell.dart';
import 'package:tunedeck/host/wrapper_sign_in.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

class _FakeWrapper implements Transport {
  new(this.answer);

  final Json Function(String method) answer;

  @override
  Future<Json> call(String method, Json params) async => answer(method);
}

void main() {
  late FakeBackend backend;
  late PlayerController player;
  late DownloadsController downloads;

  Future<void> pumpShell(
    WidgetTester tester, {
    bool youtube = true,
    CookieReader? cookies,
    WindowSignIn? signIn,
  }) async {
    backend = FakeBackend(youtubeAvailable: youtube, loggedIn: false);
    player = fakePlayer(backend, youtube: youtube);
    downloads = DownloadsController(backend);
    addTearDown(() async {
      downloads.dispose();
      player.dispose();
      await player.handler.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          backend: backend,
          player: player,
          downloads: downloads,
          youtubeAvailable: youtube,
          cookieReader: cookies,
          signIn: signIn,
          loginWebView: fakeLoginWebView,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Iterable<String> labels(WidgetTester tester) => tester
      .widgetList<NavigationDestination>(find.byType(NavigationDestination))
      .map((d) => d.label);

  testWidgets('YouTube host: six tabs, every callback reaches the player', (
    tester,
  ) async {
    await pumpShell(tester, cookies: FakeCookieReader());
    expect(labels(tester), [
      'Home',
      'Search',
      'Library',
      'Podcasts',
      'Downloads',
      'Settings',
    ]);
    expect(find.byType(MiniPlayer), findsOneWidget);

    tester
        .widget<HomeScreen>(find.byType(HomeScreen, skipOffstage: false))
        .onPlayTracks(backend.tracks, 1);
    await tester.pumpAndSettle();
    expect(player.current?.title, 'Fake song 2');

    final episodes = await backend.rssEpisodes('https://fake/feed');
    tester
        .widget<PodcastsScreen>(
          find.byType(PodcastsScreen, skipOffstage: false),
        )
        .onPlayEpisode(episodes.first);
    await tester.pumpAndSettle();
    expect(player.current, isA<EpisodeItem>());

    tester
        .widget<DownloadsScreen>(
          find.byType(DownloadsScreen, skipOffstage: false),
        )
        .onPlayLocal(const [localTrack], 0);
    await tester.pumpAndSettle();
    expect(player.current?.title, 'Local A');

    // Library screens' "log in" banners reach the same login flow.
    tester
        .widget<HomeScreen>(find.byType(HomeScreen, skipOffstage: false))
        .onLogin!();
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.podcasts));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );

    // The mini player opens now-playing as a route above the shell.
    await tester.tap(find.text('Local A').first);
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingScreen), findsOneWidget);
  });

  testWidgets('login: Settings opens the login screen; success reloads', (
    tester,
  ) async {
    await pumpShell(tester, cookies: FakeCookieReader());
    final login = tester
        .widget<SettingsScreen>(
          find.byType(SettingsScreen, skipOffstage: false),
        )
        .onLogin();
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    await tester.tap(find.text('fake google accounts.google.com'));
    await tester.pumpAndSettle();
    await login;
    expect(find.byType(LoginScreen), findsNothing);
    expect(backend.loggedIn, isTrue);
  });

  testWidgets('login on the PC: the sign-in window, then a reload', (
    tester,
  ) async {
    final calls = <String>[];
    await pumpShell(
      tester,
      signIn: WrapperSignIn(
        _FakeWrapper((method) {
          calls.add(method);
          return {if (method == 'login_poll') 'logged_in': true};
        }),
      ),
    );
    final login = tester
        .widget<SettingsScreen>(
          find.byType(SettingsScreen, skipOffstage: false),
        )
        .onLogin();
    await tester.pumpAndSettle();
    await login;
    expect(calls, ['login_open', 'login_poll']);
    expect(find.byType(WindowLoginScreen), findsNothing);
  });

  testWidgets('the first song on the PC asks for the login, then plays', (
    tester,
  ) async {
    final calls = <String>[];
    await pumpShell(
      tester,
      signIn: WrapperSignIn(
        _FakeWrapper((method) {
          calls.add(method);
          return {if (method == 'login_poll') 'logged_in': true};
        }),
      ),
    );
    Future<void> play(int index) async {
      tester
          .widget<HomeScreen>(find.byType(HomeScreen, skipOffstage: false))
          .onPlayTracks(backend.tracks, index);
      await tester.pumpAndSettle();
    }

    await play(0);
    expect(calls, ['login_open', 'login_poll']);
    expect(player.current?.title, backend.tracks[0].title);
    await play(1);
    expect(calls, hasLength(2));
    expect(player.current?.title, backend.tracks[1].title);
  });

  testWidgets('Settings: Diagnostics has log upload and copy diagnostics', (
    tester,
  ) async {
    await pumpShell(tester);
    final tiles = tester
        .widget<SettingsScreen>(
          find.byType(SettingsScreen, skipOffstage: false),
        )
        .extraTiles;
    expect(tiles.whereType<LogUploadTile>(), hasLength(1));
    final copy = find.byType(CopyDiagnosticsButton, skipOffstage: false);
    expect(copy, findsOneWidget);
    expect(tester.widget<CopyDiagnosticsButton>(copy).error, isNull);
    expect(
      find.byIcon(Icons.bug_report_outlined, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('Settings: ends on the kuhy credit', (tester) async {
    await pumpShell(tester);
    final tiles = tester
        .widget<SettingsScreen>(
          find.byType(SettingsScreen, skipOffstage: false),
        )
        .extraTiles;
    expect(tiles.last, isA<Padding>());
    expect(find.byType(KuhyCredit, skipOffstage: false), findsOneWidget);
  });

  testWidgets('desktop host: podcasts, downloads, settings only', (
    tester,
  ) async {
    await pumpShell(tester, youtube: false);
    expect(labels(tester), ['Podcasts', 'Downloads', 'Settings']);
    // No cookie reader: login is a no-op rather than a dead WebView.
    await tester
        .widget<SettingsScreen>(
          find.byType(SettingsScreen, skipOffstage: false),
        )
        .onLogin();
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsNothing);
  });

  testWidgets('TunedeckApp themes the shell', (tester) async {
    final backend = FakeBackend();
    final player = fakePlayer(backend);
    final downloads = DownloadsController(backend);
    addTearDown(() async {
      downloads.dispose();
      player.dispose();
      await player.handler.dispose();
    });
    await tester.pumpWidget(
      TunedeckApp(
        backend: backend,
        player: player,
        downloads: downloads,
        youtubeAvailable: false,
      ),
    );
    await tester.pumpAndSettle();
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme?.brightness, Brightness.light);
    expect(app.darkTheme?.brightness, Brightness.dark);
    expect(find.byType(AppShell), findsOneWidget);

    // Library "Download" goes through the root controller (Downloads tab).
    final start = tester
        .widget<TrackDownloader>(find.byType(TrackDownloader))
        .start;
    final job = await start(backend.tracks.first);
    expect(job.jobId, isNotEmpty);
    expect(downloads.jobs.single.title, 'Fake song 1');
  });

  testWidgets('now playing: the artist line opens the artist page', (
    tester,
  ) async {
    await pumpShell(tester);
    await player.playItems([YoutubeItem(backend.tracks[1])]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fake song 2').first); // mini player
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('now-playing-artist')));
    await tester.pumpAndSettle();
    expect(find.byType(ArtistScreen), findsOneWidget);
    expect(find.text('1.2M subscribers'), findsOneWidget);
    // A song played from the artist page reaches the one player.
    await tester.tap(find.text('Fake song 3'));
    await tester.pumpAndSettle();
    expect(player.current?.title, 'Fake song 3');
  });
}
