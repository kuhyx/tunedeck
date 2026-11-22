import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';
import 'support/rows.dart';

void main() {
  group('add to playlist', () {
    Future<FlakyBackend> openPicker(
      WidgetTester tester, {
      FlakyBackend? backend,
      VoidCallback? onLogin,
    }) async {
      final b = backend ?? FlakyBackend();
      await pumpApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddToPlaylist(
              context,
              backend: b,
              track: b.tracks[2],
              onLogin: onLogin,
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return b;
    }

    testWidgets('adds to an existing playlist', (tester) async {
      final b = await openPicker(tester);
      await tester.tap(find.text('Fake playlist'));
      await tester.pumpAndSettle();
      expect(b.calls, contains('addPlaylistItems:PL1/fake-3'));
      expect(find.text('Added to Fake playlist'), findsOneWidget);
    });

    testWidgets('New playlist creates then adds', (tester) async {
      final b = await openPicker(tester);
      await tester.tap(find.bySemanticsLabel('New playlist'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '  Road trip ');
      expect(find.byTooltip('Cancel'), findsOneWidget);
      expect(find.byTooltip('Create'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Create'));
      await tester.pumpAndSettle();
      expect(b.calls, contains('createPlaylist:Road trip'));
      expect(b.calls, contains('addPlaylistItems:PL2/fake-3'));
      expect(find.text('Added to Road trip'), findsOneWidget);
    });

    testWidgets('submitting from the keyboard works', (tester) async {
      final b = await openPicker(tester);
      await tester.tap(find.bySemanticsLabel('New playlist'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Kb');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(b.calls, contains('createPlaylist:Kb'));
    });

    testWidgets('cancel or blank title creates nothing', (tester) async {
      final b = await openPicker(tester);
      await tester.tap(find.bySemanticsLabel('New playlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('New playlist'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.bySemanticsLabel('Create'));
      await tester.pumpAndSettle();
      expect(b.calls.where((c) => c.startsWith('createPlaylist')), isEmpty);
    });

    testWidgets('create failure is reported', (tester) async {
      final b = FlakyBackend()..failures['createPlaylist'] = notLoggedIn;
      await openPicker(tester, backend: b);
      await tester.tap(find.bySemanticsLabel('New playlist'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'X');
      await tester.tap(find.bySemanticsLabel('Create'));
      await tester.pumpAndSettle();
      expect(find.text('Log in to YouTube Music first'), findsOneWidget);
    });

    testWidgets('add failure is reported', (tester) async {
      final b = FlakyBackend()..failures['addPlaylistItems'] = networkDown;
      await openPicker(tester, backend: b);
      await tester.tap(find.text('Fake playlist'));
      await tester.pumpAndSettle();
      expect(find.text('offline'), findsOneWidget);
    });

    testWidgets('no playlists shows the empty hint', (tester) async {
      await openPicker(tester, backend: FlakyBackend()..empty = true);
      expect(find.bySemanticsLabel('No playlists yet'), findsOneWidget);
    });

    testWidgets('logged out shows the banner', (tester) async {
      var logins = 0;
      await openPicker(
        tester,
        backend: FlakyBackend(loggedIn: false),
        onLogin: () => logins++,
      );
      await tester.tap(find.bySemanticsLabel('Log in'));
      expect(logins, 1);
    });

    testWidgets('via the track menu', (tester) async {
      final b = await pumpRow(tester);
      await openMenu(tester);
      await tester.tap(find.bySemanticsLabel('Add to playlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fake playlist'));
      await tester.pumpAndSettle();
      expect(b.calls, contains('addPlaylistItems:PL1/fake-3'));
    });
  });
}
