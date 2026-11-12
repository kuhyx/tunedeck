import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

Future<void> pumpLibrary(
  WidgetTester tester,
  FlakyBackend backend, {
  PlayTracks? onPlay,
  VoidCallback? onLogin,
}) => pumpApp(
  tester,
  LibraryScreen(
    backend: backend,
    onPlayTracks: onPlay ?? (_, _) {},
    onLogin: onLogin,
  ),
);

Future<void> pumpPlaylist(
  WidgetTester tester,
  FlakyBackend backend, {
  PlayTracks? onPlay,
}) => pumpApp(
  tester,
  PlaylistScreen(
    backend: backend,
    playlistId: 'PL1',
    title: 'Fake playlist',
    onPlayTracks: onPlay ?? (_, _) {},
  ),
);

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  group('LibraryScreen', () {
    testWidgets('lists playlists and opens one', (tester) async {
      await pumpLibrary(tester, FlakyBackend());
      expect(find.text('Fake playlist'), findsOneWidget);
      await tester.longPress(find.text('Fake playlist'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(BottomSheet), matching: find.text('2')),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fake playlist'));
      await settle(tester);
      expect(find.text('Fake song 3'), findsOneWidget);
    });

    testWidgets('Liked songs entry opens liked songs', (tester) async {
      await pumpLibrary(tester, FlakyBackend());
      await tester.tap(find.bySemanticsLabel('Liked songs'));
      await settle(tester);
      expect(find.text('Fake song 2'), findsOneWidget);
    });

    testWidgets('no playlists still shows Liked songs', (tester) async {
      await pumpLibrary(tester, FlakyBackend()..empty = true);
      expect(find.bySemanticsLabel('No playlists yet'), findsOneWidget);
      expect(find.bySemanticsLabel('Liked songs'), findsOneWidget);
    });

    testWidgets('logged out shows the banner', (tester) async {
      var logins = 0;
      await pumpLibrary(
        tester,
        FlakyBackend(loggedIn: false),
        onLogin: () => logins++,
      );
      await tester.tap(find.bySemanticsLabel('Log in'));
      expect(logins, 1);
    });

    testWidgets('youtube unavailable', (tester) async {
      await pumpLibrary(tester, FlakyBackend(youtubeAvailable: false));
      expect(
        find.bySemanticsLabel('YouTube unavailable on this device'),
        findsOneWidget,
      );
    });
  });

  group('PlaylistScreen', () {
    testWidgets('shows tracks and plays', (tester) async {
      int? index;
      await pumpPlaylist(tester, FlakyBackend(), onPlay: (_, i) => index = i);
      expect(find.text('Fake playlist'), findsOneWidget);
      await tester.tap(find.text('Fake song 3'));
      expect(index, 1);
    });

    testWidgets('remove from playlist drops the row', (tester) async {
      final backend = FlakyBackend();
      await pumpPlaylist(tester, backend);
      await tester.tap(find.bySemanticsLabel('More').first);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Remove from playlist'));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('removePlaylistItems:fake-1'));
      expect(find.text('Fake song 1'), findsNothing);
      expect(find.text('Fake song 3'), findsOneWidget);
      expect(find.text('Removed "Fake song 1"'), findsOneWidget);
    });

    testWidgets('failed removal keeps the row and reports', (tester) async {
      final backend = FlakyBackend()
        ..failures['removePlaylistItems'] = networkDown;
      await pumpPlaylist(tester, backend);
      await tester.tap(find.bySemanticsLabel('More').first);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Remove from playlist'));
      await tester.pumpAndSettle();
      expect(find.text('Fake song 1'), findsOneWidget);
      expect(find.text('offline'), findsOneWidget);
    });

    testWidgets('removing the last track shows the empty state', (
      tester,
    ) async {
      await pumpPlaylist(tester, FlakyBackend());
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.bySemanticsLabel('More').first);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Remove from playlist'));
        await tester.pumpAndSettle();
      }
      expect(find.bySemanticsLabel('This playlist is empty'), findsOneWidget);
    });

    testWidgets('empty playlist', (tester) async {
      await pumpPlaylist(tester, FlakyBackend()..emptyPlaylist = true);
      expect(find.bySemanticsLabel('This playlist is empty'), findsOneWidget);
    });

    testWidgets('unknown playlist reports not found', (tester) async {
      await pumpApp(
        tester,
        PlaylistScreen(
          backend: FlakyBackend(),
          playlistId: 'nope',
          onPlayTracks: (_, _) {},
        ),
      );
      expect(find.bySemanticsLabel('Something went wrong'), findsOneWidget);
    });
  });
}
