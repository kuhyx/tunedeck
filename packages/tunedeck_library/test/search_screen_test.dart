import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

const _debounce = Duration(milliseconds: 400);

Future<void> pumpSearch(
  WidgetTester tester,
  FlakyBackend backend, {
  PlayTracks? onPlay,
  VoidCallback? onLogin,
}) => pumpApp(
  tester,
  SearchScreen(
    backend: backend,
    onPlayTracks: onPlay ?? (_, _) {},
    onLogin: onLogin,
  ),
);

Future<void> type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
}

Future<void> afterDebounce(WidgetTester tester) async {
  await tester.pump(_debounce);
  await tester.pump();
  await tester.pump();
}

List<String> searches(FlakyBackend b, String method) =>
    b.calls.where((c) => c.startsWith('$method:')).toList();

void main() {
  testWidgets('starts with a prompt and no search', (tester) async {
    final b = FlakyBackend();
    await pumpSearch(tester, b);
    expect(
      find.bySemanticsLabel('Type a song, artist or video to start.'),
      findsOneWidget,
    );
    expect(searches(b, 'searchMusic'), isEmpty);
  });

  testWidgets('debounces keystrokes into one search', (tester) async {
    final b = FlakyBackend();
    await pumpSearch(tester, b);
    await type(tester, 'Fake');
    await tester.pump(const Duration(milliseconds: 200));
    await type(tester, 'Fake song 3');
    await tester.pump(const Duration(milliseconds: 300));
    expect(searches(b, 'searchMusic'), isEmpty); // still inside the window
    await afterDebounce(tester);
    expect(searches(b, 'searchMusic'), ['searchMusic:Fake song 3/songs']);
    expect(find.widgetWithText(ListTile, 'Fake song 3'), findsOneWidget);
  });

  testWidgets('submit searches immediately and plays results', (tester) async {
    final b = FlakyBackend();
    int? index;
    await pumpSearch(tester, b, onPlay: (_, i) => index = i);
    await type(tester, 'Fake');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump();
    expect(searches(b, 'searchMusic'), ['searchMusic:Fake/songs']);
    await tester.tap(find.text('Fake song 4'));
    expect(index, 3);
    await tester.pump(_debounce); // the pending timer must be cancelled
    expect(searches(b, 'searchMusic'), hasLength(1));
  });

  testWidgets('filter chips route to songs or collections', (tester) async {
    final b = FlakyBackend();
    await pumpSearch(tester, b);
    await type(tester, 'Fake');
    await afterDebounce(tester);
    for (final f in MusicFilter.values.skip(1)) {
      await tester.tap(find.widgetWithText(ChoiceChip, _cap(f.name)));
      await tester.pump();
      await tester.pump();
    }
    expect(searches(b, 'searchMusic'), ['searchMusic:Fake/songs']);
    expect(searches(b, 'searchCollections'), [
      'searchCollections:Fake/albums',
      'searchCollections:Fake/artists',
      'searchCollections:Fake/playlists',
      'searchCollections:Fake/podcasts',
    ]);
  });

  testWidgets('non-song filters list collections and open one', (tester) async {
    final b = FlakyBackend();
    int? index;
    await pumpSearch(tester, b, onPlay: (_, i) => index = i);
    await type(tester, 'Fake');
    await afterDebounce(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Albums'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Fake album'), findsOneWidget);
    expect(find.text('Fake Artist'), findsOneWidget);
    await tester.tap(find.text('Fake album'));
    await tester.pumpAndSettle();
    expect(b.calls, contains('browse:MPRE-fake/album'));
    await tester.tap(find.text('Fake song 2'));
    expect(index, 1);
  });

  testWidgets('collection filters: prompt, empty, errors', (tester) async {
    final b = FlakyBackend();
    await pumpSearch(tester, b);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Artists'));
    await tester.pump();
    expect(
      find.bySemanticsLabel('Type a song, artist or video to start.'),
      findsOneWidget,
    );
    b.empty = true;
    await type(tester, 'zzz');
    await afterDebounce(tester);
    expect(find.bySemanticsLabel('No results'), findsOneWidget);
    b.failures['searchCollections'] = ytUnavailable;
    await type(tester, 'yyy');
    await afterDebounce(tester);
    expect(
      find.bySemanticsLabel('YouTube unavailable on this device'),
      findsOneWidget,
    );
  });

  testWidgets('YouTube tab searches all of YouTube once and keeps state', (
    tester,
  ) async {
    final b = FlakyBackend();
    await pumpSearch(tester, b);
    await type(tester, 'Fake song 2');
    await afterDebounce(tester);
    await tester.tap(find.byIcon(Icons.smart_display));
    await tester.pumpAndSettle();
    expect(searches(b, 'searchYoutube'), ['searchYoutube:Fake song 2/videos']);
    expect(find.widgetWithText(ListTile, 'Fake song 2'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(TabBar),
        matching: find.byIcon(Icons.music_note),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.smart_display));
    await tester.pumpAndSettle();
    expect(searches(b, 'searchYoutube'), hasLength(1));
    expect(searches(b, 'searchMusic'), hasLength(1));
  });

  testWidgets('YouTube tab shows the prompt before any query', (tester) async {
    await pumpSearch(tester, FlakyBackend());
    await tester.tap(find.byIcon(Icons.smart_display));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Type a song, artist or video to start.'),
      findsOneWidget,
    );
  });

  testWidgets('no results', (tester) async {
    await pumpSearch(tester, FlakyBackend());
    await type(tester, 'zzz');
    await afterDebounce(tester);
    expect(find.bySemanticsLabel('No results'), findsOneWidget);
  });

  testWidgets('same text twice does not search twice', (tester) async {
    final b = FlakyBackend();
    await pumpSearch(tester, b);
    await type(tester, 'Fake');
    await afterDebounce(tester);
    await type(tester, ' Fake ');
    await afterDebounce(tester);
    expect(searches(b, 'searchMusic'), hasLength(1));
  });

  testWidgets('network error retries', (tester) async {
    final b = FlakyBackend()..failures['searchMusic'] = networkDown;
    await pumpSearch(tester, b);
    await type(tester, 'Fake');
    await afterDebounce(tester);
    expect(find.byIcon(Icons.wifi_off), findsOneWidget);
    b.failures.clear();
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Fake song 1'), findsOneWidget);
  });

  testWidgets('not_logged_in during search shows the banner', (tester) async {
    var logins = 0;
    final b = FlakyBackend()..failures['searchYoutube'] = notLoggedIn;
    await pumpSearch(tester, b, onLogin: () => logins++);
    await type(tester, 'Fake');
    await afterDebounce(tester);
    await tester.tap(find.byIcon(Icons.smart_display));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Log in'));
    expect(logins, 1);
  });

  testWidgets('youtube_unavailable from capabilities hides the search', (
    tester,
  ) async {
    await pumpSearch(tester, FlakyBackend(youtubeAvailable: false));
    expect(
      find.bySemanticsLabel('YouTube unavailable on this device'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('youtube_unavailable from a search is shown in the tab', (
    tester,
  ) async {
    final b = FlakyBackend()..failures['searchYoutube'] = ytUnavailable;
    await pumpSearch(tester, b);
    await type(tester, 'Fake');
    await afterDebounce(tester);
    await tester.tap(find.byIcon(Icons.smart_display));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('YouTube unavailable on this device'),
      findsOneWidget,
    );
  });

  testWidgets('a failing capabilities call is ignored', (tester) async {
    final b = FlakyBackend()..failures['capabilities'] = networkDown;
    await pumpSearch(tester, b);
    expect(find.byType(TextField), findsOneWidget);
  });
}

String _cap(String s) => s[0].toUpperCase() + s.substring(1);
