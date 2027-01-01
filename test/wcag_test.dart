/// WCAG 2.2 AAA: every screen, dialog, sheet and its empty and error states.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../packages/tunedeck_library/test/support/harness.dart';

import 'package:tunedeck/site/library.dart';
import 'package:tunedeck/site/site_ui.dart';

import 'site/memory_storage.dart';
import 'support/rig.dart';

void main() {
  late FlakyBackend backend;
  late PlayerController player;
  late DownloadsController downloads;
  const tabs = [
    'Home',
    'Search',
    'Library',
    'Podcasts',
    'Downloads',
    'Settings',
  ];

  Future<void> pump(
    WidgetTester tester, {
    bool loggedIn = true,
    FlakyBackend? fake,
    bool playing = true,
    bool youtube = true,
    double height = 914,
    WindowSignIn? signIn,
    bool settle = true,
  }) async {
    tester.view
      ..physicalSize = Size(411, height)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backend = fake ?? FlakyBackend(loggedIn: loggedIn);
    player = fakePlayer(backend);
    downloads = DownloadsController(backend);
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
        settings: SettingsController(backend),
        youtubeAvailable: youtube,
        cookieReader: FakeCookieReader(),
        signIn: signIn,
      ),
    );
    if (playing) {
      await player.playItems([for (final t in backend.tracks) YoutubeItem(t)]);
    }
    // A spinner never settles: pumpAndSettle would run its timers out.
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    expect(finder, findsWidgets);
    await tester.tap(finder.first);
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tap(
      tester,
      find.byType(NavigationDestination).at(tabs.indexOf(name)),
    );
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  for (final name in tabs) {
    testWidgets('tab $name', (tester) async {
      await pump(tester);
      await tab(tester, name);
      await expectWcagAaa(tester);
    });
  }

  Future<void> check(WidgetTester tester) => expectWcagAaa(tester);

  Future<void> hold(WidgetTester tester, Finder finder) async {
    await tester.longPress(finder.first);
    await tester.pumpAndSettle();
  }

  Future<void> dismiss(WidgetTester tester) async {
    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();
  }

  testWidgets('song menu, add to playlist and new playlist', (tester) async {
    await pump(tester);
    await hold(tester, find.bySemanticsLabel(backend.tracks[1].title));
    await check(tester);
    await tap(tester, find.bySemanticsLabel('Add to playlist'));
    await check(tester);
    await tap(tester, find.bySemanticsLabel('New playlist'));
    await check(tester);
  });

  testWidgets('now playing, queue and save dialog', (tester) async {
    await pump(tester);
    await tap(tester, find.byKey(const ValueKey('mini-player')));
    await check(tester);
    await tap(tester, find.bySemanticsLabel('Save queue as playlist'));
    await check(tester);
    await back(tester);
    await tap(tester, find.bySemanticsLabel('Queue'));
    await check(tester);
  });

  testWidgets('search: results, nothing found, error, youtube', (tester) async {
    await pump(tester);
    await tab(tester, 'Search');
    Future<void> search(String q) async {
      await tester.enterText(find.byType(TextField).first, q);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }

    // The fake matches by case: 'fake' would find nothing.
    await search('Fake');
    expect(find.text('Fake song 3'), findsOneWidget);
    await check(tester);
    await tap(tester, find.byType(Tab).at(1));
    expect(find.text('Fake song 3'), findsOneWidget);
    await check(tester);
    backend.empty = true;
    await search('nothing');
    expect(find.bySemanticsLabel('No results'), findsOneWidget);
    await check(tester);
    await tap(tester, find.byType(Tab).at(0));
    expect(find.text('Fake song 3'), findsNothing);
    await check(tester);
    backend.failures['searchMusic'] = const BackendException(
      ErrorCode.network,
      'boom',
    );
    await search('broken');
    expect(find.byType(BackendErrorView), findsOneWidget);
    await check(tester);
  });

  testWidgets('library: liked songs, playlist', (tester) async {
    await pump(tester);
    await tab(tester, 'Library');
    await tap(tester, find.byKey(const ValueKey('liked')));
    await check(tester);
    await back(tester);
    await tap(tester, find.bySemanticsLabel(RegExp('^Fake playlist')));
    await check(tester);
  });

  testWidgets('logged out, and the sign-in screen', (tester) async {
    await pump(tester, loggedIn: false, playing: false);
    for (final name in ['Home', 'Library', 'Settings']) {
      await tab(tester, name);
      await check(tester);
    }
  });

  testWidgets('the sign-in screen', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        darkTheme: buildDarkTheme(),
        home: LoginScreen(
          backend: FakeBackend(loggedIn: false),
          cookieReader: FakeCookieReader(),
          webViewBuilder: fakeLoginWebView,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await check(tester);
  });

  testWidgets('empty library and podcasts', (tester) async {
    await pump(tester, fake: FlakyBackend()..empty = true, playing: false);
    for (final name in ['Home', 'Library', 'Podcasts']) {
      await tab(tester, name);
      await check(tester);
    }
  });

  testWidgets('feed, its details and adding one', (tester) async {
    await pump(tester);
    await tab(tester, 'Podcasts');
    await tap(tester, find.bySemanticsLabel(RegExp('[Aa]dd')));
    await check(tester);
  });

  Finder label(Pattern text) => find.bySemanticsLabel(text);

  testWidgets('podcasts: a feed, its details, unsubscribe', (tester) async {
    final fake = FlakyBackend();
    await fake.rssSubscribe('https://a.example/rss');
    await pump(tester, fake: fake);
    await tab(tester, 'Podcasts');
    await check(tester);
    await hold(tester, label(RegExp('^Show at')));
    await check(tester);
    await dismiss(tester);
    await tap(tester, label(RegExp('^Show at')));
    await check(tester);
    await tap(tester, label('Download'));
    // Let the toast go: design_system keeps the colour of the theme it was
    // shown in, and the check switches themes (a fault in utils).
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await check(tester);
    await tap(tester, label('Unsubscribe'));
    await check(tester);
  });

  testWidgets('adding a feed: address, search, nothing found', (tester) async {
    await pump(tester, fake: _Host());
    await tab(tester, 'Podcasts');
    await tap(tester, label('Add podcast'));
    await check(tester);
    await tap(tester, label('Search'));
    await check(tester);
    await tester.enterText(find.byType(TextField).last, 'show');
    await tap(tester, label('Search podcasts'));
    expect(find.text('Show show'), findsOneWidget);
    await check(tester);
    backend.empty = true;
    await tester.enterText(find.byType(TextField).last, 'zzz');
    await tap(tester, label('Search podcasts'));
    expect(find.text('Show show'), findsNothing);
    expect(find.text('Show zzz'), findsNothing);
    await check(tester);
  });

  testWidgets('downloads: menus, a file, selection and delete', (tester) async {
    final fake = FlakyBackend();
    await fake.downloadTrack(fake.tracks.first.videoId);
    await fake.downloadTrack(fake.tracks[1].videoId);
    await pump(tester, fake: fake);
    await tab(tester, 'Downloads');
    await check(tester);
    await tap(tester, label('Sort'));
    await check(tester);
    await dismiss(tester);
    await tap(tester, label('Query filters'));
    await check(tester);
    await dismiss(tester);
    await tap(tester, label('Auto download'));
    await check(tester);
    await dismiss(tester);
    await hold(tester, label(RegExp('^${fake.tracks.first.title}')));
    await check(tester);
    await tap(tester, label('Details'));
    await check(tester);
    await dismiss(tester);
    await tap(tester, label('Delete selected'));
    await check(tester);
  });

  testWidgets('downloads: nothing matches', (tester) async {
    final fake = FlakyBackend();
    await fake.downloadTrack(fake.tracks.first.videoId);
    await pump(tester, fake: fake, playing: false);
    await tab(tester, 'Downloads');
    await tester.enterText(find.byType(TextField).first, 'qqqq');
    await tester.pumpAndSettle();
    await check(tester);
  });

  testWidgets('artist, its songs, an album', (tester) async {
    await pump(tester);
    await hold(tester, label(backend.tracks[1].title));
    await tap(tester, label('Go to artist'));
    expect(find.byType(ArtistScreen), findsOneWidget);
    await check(tester);
    await tap(tester, label('Show all'));
    expect(find.byType(ArtistSectionScreen), findsOneWidget);
    await check(tester);
    await back(tester);
    await tap(tester, label(RegExp('^Fake album')));
    expect(find.byType(CollectionScreen), findsOneWidget);
    await check(tester);
  });

  testWidgets('picking one of two artists', (tester) async {
    final fake = FlakyBackend();
    fake.tracks[1] = const Track(
      videoId: 'fake-2',
      title: 'Fake duet',
      artists: ['Fake Artist', 'Guest'],
      artistIds: [FakeBackend.artistId, 'UC-fake-guest'],
      durationS: 182,
    );
    await pump(tester, fake: fake);
    await hold(tester, label('Fake duet'));
    await tap(tester, label('Go to artist'));
    expect(find.widgetWithText(ListTile, 'Guest'), findsOneWidget);
    await check(tester);
  });

  testWidgets('a channel and each of its tabs', (tester) async {
    await pump(tester);
    await tab(tester, 'Search');
    await tap(tester, find.byType(Tab).at(1));
    await tester.enterText(find.byType(TextField).first, 'Fake');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Fake song 3'), findsOneWidget);
    await check(tester);
    await tap(tester, find.byTooltip('More'));
    expect(label('Go to channel'), findsOneWidget);
    await check(tester);
    await tap(tester, label('Go to channel'));
    expect(find.byType(ChannelScreen), findsOneWidget);
    await check(tester);
    for (var i = 1; i < ChannelTab.values.length; i++) {
      await tap(
        tester,
        find
            .descendant(
              of: find.byType(ChannelScreen),
              matching: find.byType(Tab),
            )
            .at(i),
      );
      await check(tester);
    }
  });

  // Settings is taller than a phone: a tall window shows every row at once.
  Future<void> settings(
    WidgetTester tester,
    _Host fake, {
    bool youtube = true,
    bool settle = true,
  }) async {
    await pump(
      tester,
      fake: fake,
      playing: false,
      youtube: youtube,
      height: 2000,
      settle: settle,
    );
    await tester.pump();
    await tester.tap(find.byType(NavigationDestination).last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('settings: yt-dlp downloading, then missing', (tester) async {
    await settings(tester, _Host()..noVersion = true, settle: false);
    expect(find.byKey(const Key('ytdlp-busy')), findsOneWidget);
    await check(tester);
    await tester.pump(versionPollInterval * (versionPollLimit + 1));
    await tester.pump(versionPollInterval);
    expect(find.byKey(const Key('ytdlp-missing')), findsOneWidget);
    await check(tester);
  });

  testWidgets('settings: updating, updated, update failed', (tester) async {
    final gate = Completer<void>();
    final fake = _Host()..updateGate = gate;
    await settings(tester, fake);
    await tester.tap(find.bySemanticsLabel('Update yt-dlp (master)'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppProgress), findsWidgets);
    await check(tester);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Updated'), findsOneWidget);
    await check(tester);
    fake
      ..updateGate = null
      ..failures['ytdlpUpdate'] = const BackendException(
        ErrorCode.network,
        'offline',
      );
    await tap(tester, label('Update yt-dlp (master)'));
    expect(find.textContaining('Failed:'), findsOneWidget);
    await check(tester);
  });

  testWidgets('settings: every section fails to load', (tester) async {
    final fake = _Host()
      ..failures['capabilities'] = const BackendException(
        ErrorCode.network,
        'offline',
      )
      ..failures['ytdlpVersion'] = const BackendException(
        ErrorCode.network,
        'offline',
      )
      ..failures['authStatus'] = const BackendException(
        ErrorCode.network,
        'offline',
      );
    await settings(tester, fake);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Retry'), findsNWidgets(3));
    await check(tester);
  });

  testWidgets('settings: a device without YouTube', (tester) async {
    await settings(tester, _Host(youtubeAvailable: false), youtube: false);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('youtube-disabled')), findsOneWidget);
    await check(tester);
  });

  testWidgets('downloads: jobs running and failed', (tester) async {
    final gate = Completer<void>();
    final fake = _Host()..downloadGate = gate;
    await pump(tester, fake: fake, playing: false);
    await tab(tester, 'Downloads');
    unawaited(downloads.startTrack('fake-1', title: 'Fake song 1'));
    fake
      ..downloadGate = null
      ..failures['downloadTrack'] = const BackendException(
        ErrorCode.network,
        'offline',
      );
    await downloads.startTrack('fake-2', title: 'Fake song 2');
    await tester.pump(const Duration(seconds: 1));
    final chip = find.byKey(const ValueKey('downloads-jobs'));
    expect(chip, findsOneWidget);
    await check(tester);
    await tester.tap(chip);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(DownloadJobTile), findsNWidgets(2));
    await check(tester);
    gate.complete();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the PC sign-in window: waiting and failed', (tester) async {
    final signIn = _SignIn();
    await pump(
      tester,
      loggedIn: false,
      playing: false,
      height: 2000,
      signIn: signIn,
    );
    await tab(tester, 'Settings');
    await tester.tap(find.byTooltip('Login'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(WindowLoginScreen), findsOneWidget);
    await check(tester);
    signIn.opened.completeError(
      const BackendException(ErrorCode.network, 'offline'),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Retry'), findsOneWidget);
    await check(tester);
  });

  testWidgets('home cannot load', (tester) async {
    await pump(
      tester,
      fake: FlakyBackend()
        ..failures['home'] = const BackendException(ErrorCode.network, 'boom'),
    );
    expect(find.byType(BackendErrorView), findsOneWidget);
    await check(tester);
  });

  Future<SiteLibrary> website(WidgetTester tester, MemoryStorage store) async {
    tester.view
      ..physicalSize = const Size(411, 914)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final library = await SiteLibrary.open(store);
    final backend = JsonBackend(library);
    player = fakePlayer(backend, youtube: false);
    final mine = player;
    addTearDown(() async {
      mine.dispose();
      await mine.handler.dispose();
    });
    await tester.pumpWidget(
      SiteApp(
        library: library,
        backend: backend,
        player: player,
        pickFiles: ({required folder}) async => [],
        canPickFolder: true,
      ),
    );
    await tester.pumpAndSettle();
    return library;
  }

  testWidgets('the website: library, add menu, nothing picked', (tester) async {
    await website(tester, MemoryStorage());
    await check(tester);
    await tap(tester, find.byTooltip('Add'));
    await check(tester);
  });

  testWidgets('the website: now playing, lyrics, save dialog, playlists', (
    tester,
  ) async {
    await website(tester, MemoryStorage());
    await tap(tester, find.text('Paper Boats'));
    await tap(tester, find.byKey(const ValueKey('mini-player')));
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    await check(tester);
    await tap(tester, find.byTooltip('Lyrics'));
    expect(find.text('Fold a page into a boat'), findsOneWidget);
    await check(tester);
    await back(tester);
    await player.jumpTo(
      player.items.indexWhere(
        (i) => (i as LocalItem).track.title == 'Night Tram',
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Lyrics'));
    expect(find.bySemanticsLabel('No lyrics for this file'), findsOneWidget);
    await check(tester);
    await back(tester);
    await tap(tester, label('Save queue as playlist'));
    expect(find.byType(AlertDialog), findsOneWidget);
    await check(tester);
    await back(tester);
    await back(tester);
    await tap(tester, find.byType(NavigationDestination).at(1));
    expect(find.text('Samples'), findsOneWidget);
    await check(tester);
    await tap(tester, find.byTooltip('Delete'));
    expect(find.text('Samples'), findsNothing);
    await check(tester);
  });

  testWidgets('the website with no files', (tester) async {
    await website(tester, MemoryStorage()..state = '{}');
    expect(find.text('Paper Boats'), findsNothing);
    await check(tester);
  });
}

/// A host whose yt-dlp, downloads and account can wait or fail.
class _Host extends FlakyBackend {
  _Host({super.youtubeAvailable});

  bool noVersion = false;
  Completer<void>? updateGate;
  Completer<void>? downloadGate;

  void _fail(String method) {
    if (failures[method] case final f?) throw f;
  }

  @override
  Future<String?> ytdlpVersion() async {
    _fail('ytdlpVersion');
    return noVersion ? null : super.ytdlpVersion();
  }

  @override
  Future<String> ytdlpUpdate() async {
    await updateGate?.future;
    _fail('ytdlpUpdate');
    return super.ytdlpUpdate();
  }

  @override
  Future<List<Feed>> rssSearch(String query) async =>
      empty ? [] : super.rssSearch(query);

  @override
  Future<AuthStatus> authStatus() async {
    _fail('authStatus');
    return super.authStatus();
  }

  @override
  Future<DownloadJob> downloadTrack(String videoId) async {
    await downloadGate?.future;
    return super.downloadTrack(videoId);
  }
}

/// A sign-in window that stays open until the test fails it.
class _SignIn implements WindowSignIn {
  final opened = Completer<void>();

  @override
  Future<void> open() => opened.future;

  @override
  Future<AuthStatus> poll() async => const AuthStatus(loggedIn: false);
}
