import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

void main() {
  late FlakyBackend backend;
  var logins = 0;

  Future<void> pump(
    WidgetTester tester, {
    List<String> ids = const ['fake-1', 'fake-2', 'fake-1'],
    int skipped = 0,
    bool loggedIn = true,
    bool login = true,
  }) async {
    backend = FlakyBackend()..loggedIn = loggedIn;
    logins = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => saveTracksAsPlaylist(
                context,
                backend: backend,
                videoIds: ids,
                skipped: skipped,
                onLogin: login ? () => logins++ : null,
              ),
              child: const Text('save'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('save'));
    await tester.pumpAndSettle();
  }

  Future<void> name(WidgetTester tester, String title) async {
    await tester.enterText(find.byType(TextField), title);
    await tester.tap(find.bySemanticsLabel('Create'));
    await tester.pumpAndSettle();
  }

  testWidgets('names a new playlist and adds every track once, in order', (
    tester,
  ) async {
    await pump(tester, skipped: 2);
    expect(find.bySemanticsLabel('New playlist'), findsOneWidget);
    await name(tester, '  Road trip ');
    final created = (await backend.libraryPlaylists()).last;
    expect(created.title, 'Road trip');
    final (_, tracks) = await backend.playlist(created.id);
    expect([for (final t in tracks) t.videoId], ['fake-1', 'fake-2']);
    expect(
      find.text('Saved 2 tracks to "Road trip" (skipped 2 not on YouTube)'),
      findsOneWidget,
    );
  });

  testWidgets('cancel or an empty name saves nothing', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsLabel('Cancel'));
    await tester.pumpAndSettle();
    expect(await backend.libraryPlaylists(), hasLength(1));
    await tester.tap(find.text('save'));
    await tester.pumpAndSettle();
    await name(tester, '   ');
    expect(await backend.libraryPlaylists(), hasLength(1));
  });

  testWidgets('logged out: asks to log in first', (tester) async {
    await pump(tester, loggedIn: false);
    expect(find.bySemanticsLabel('New playlist'), findsNothing);
    expect(
      find.bySemanticsLabel('Log in to YouTube Music first'),
      findsOneWidget,
    );
    expect(find.byTooltip('Cancel'), findsOneWidget);
    expect(find.byTooltip('Login'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Log in'));
    await tester.pumpAndSettle();
    expect(logins, 1);
    await tester.tap(find.text('save'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Cancel'));
    await tester.pumpAndSettle();
    expect(logins, 1);
  });

  testWidgets('logged out without a login screen: just says so', (
    tester,
  ) async {
    await pump(tester, loggedIn: false, login: false);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Log in to YouTube Music first'), findsOneWidget);
  });

  testWidgets('no YouTube tracks: nothing to save', (tester) async {
    await pump(tester, ids: const [], skipped: 3);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('No YouTube tracks in the queue to save'), findsOneWidget);
  });

  testWidgets('a failing core is an error snackbar', (tester) async {
    await pump(tester);
    backend.failures['createPlaylist'] = networkDown;
    await name(tester, 'X');
    expect(find.text('offline'), findsOneWidget);
  });
}
