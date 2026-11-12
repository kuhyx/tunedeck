import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/shell.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

void main() {
  late FakeBackend backend;
  late PlayerController player;

  Future<void> openNowPlaying(
    WidgetTester tester, {
    bool youtube = true,
    bool loggedIn = true,
  }) async {
    backend = FakeBackend(youtubeAvailable: youtube, loggedIn: loggedIn);
    player = fakePlayer(backend, youtube: youtube);
    final downloads = DownloadsController(backend);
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
          cookieReader: FakeCookieReader(),
          loginWebView: fakeLoginWebView,
        ),
      ),
    );
    await player.playItems([
      YoutubeItem(backend.tracks[1]),
      const LocalItem(localTrack),
      YoutubeItem(backend.tracks[3]),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.text(player.current!.title),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingScreen), findsOneWidget);
  }

  testWidgets('Save queue as playlist: YouTube items only, says skipped', (
    tester,
  ) async {
    await openNowPlaying(tester);
    await tester.tap(find.bySemanticsLabel('Save queue as playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Mix');
    await tester.tap(find.bySemanticsLabel('Create'));
    await tester.pumpAndSettle();
    final mix = (await backend.libraryPlaylists()).last;
    final (_, tracks) = await backend.playlist(mix.id);
    expect([for (final t in tracks) t.videoId], ['fake-2', 'fake-4']);
    expect(
      find.text('Saved 2 tracks to "Mix" (skipped 1 not on YouTube)'),
      findsOneWidget,
    );
  });

  testWidgets('logged out: Save queue offers the login screen', (tester) async {
    await openNowPlaying(tester, loggedIn: false);
    await tester.tap(find.bySemanticsLabel('Save queue as playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Log in'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Start radio from now playing: radio queue and badge', (
    tester,
  ) async {
    await openNowPlaying(tester);
    expect(find.byKey(const ValueKey('now-playing-radio')), findsNothing);
    await tester.tap(find.bySemanticsLabel('Start radio'));
    await tester.pumpAndSettle();
    expect(backend.radioCalls.first, ('fake-2', null));
    expect(player.radioActive, isTrue);
    expect(player.current?.videoId, 'fake-2');
    expect(find.byKey(const ValueKey('now-playing-radio')), findsOneWidget);
  });

  testWidgets('no YouTube: neither action', (tester) async {
    await openNowPlaying(tester, youtube: false);
    expect(find.bySemanticsLabel('Start radio'), findsNothing);
    expect(find.bySemanticsLabel('Save queue as playlist'), findsNothing);
  });
}
