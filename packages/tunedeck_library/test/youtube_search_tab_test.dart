import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

Future<FlakyBackend> searchFor(WidgetTester tester, String query) async {
  final b = FlakyBackend();
  await pumpApp(
    tester,
    SearchScreen(backend: b, onPlayTracks: (_, _) {}, debounce: Duration.zero),
  );
  await tester.enterText(find.byType(TextField), query);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
  return b;
}

Future<void> chip(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(ChoiceChip, label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('YouTube chips: videos, channels, playlists', (tester) async {
    // Tall enough for all five rows with their two-line subtitles.
    tester.view
      ..physicalSize = const Size(800, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final b = await searchFor(tester, 'Fake');
    await tester.tap(find.byIcon(Icons.smart_display));
    await tester.pumpAndSettle();
    expect(find.byType(TrackTile), findsNWidgets(5));
    await chip(tester, 'Channels');
    expect(find.text('Fake Channel'), findsOneWidget);
    await chip(tester, 'Playlists');
    expect(find.text('Fake YouTube playlist'), findsOneWidget);
    expect(b.calls.where((c) => c.startsWith('searchYoutube:')), [
      'searchYoutube:Fake/videos',
      'searchYoutube:Fake/channels',
      'searchYoutube:Fake/playlists',
    ]);
  });

  testWidgets('a channel hit opens the channel screen', (tester) async {
    await searchFor(tester, 'Fake');
    await tester.tap(find.byIcon(Icons.smart_display));
    await tester.pumpAndSettle();
    await chip(tester, 'Channels');
    await tester.tap(find.text('Fake Channel'));
    await tester.pumpAndSettle();
    expect(find.byType(ChannelScreen), findsOneWidget);
  });

  testWidgets('a playlist hit opens its videos', (tester) async {
    final b = await searchFor(tester, 'Fake');
    await tester.tap(find.byIcon(Icons.smart_display));
    await tester.pumpAndSettle();
    await chip(tester, 'Playlists');
    await tester.tap(find.text('Fake YouTube playlist'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionScreen), findsOneWidget);
    expect(b.calls.last, 'browse:PL-fake-yt/ytPlaylist');
  });

  testWidgets('YouTube: nothing found', (tester) async {
    final b = await searchFor(tester, 'Fake');
    b.empty = true;
    await tester.tap(find.byIcon(Icons.smart_display));
    await tester.pumpAndSettle();
    await chip(tester, 'Channels');
    expect(find.bySemanticsLabel('No results'), findsOneWidget);
  });

  testWidgets('Music > Artists opens the artist page, not browse', (
    tester,
  ) async {
    final b = await searchFor(tester, 'Fake');
    await chip(tester, 'Artists');
    await tester.tap(find.text('Fake Artist'));
    await tester.pumpAndSettle();
    expect(find.byType(ArtistScreen), findsOneWidget);
    expect(b.calls.where((c) => c.startsWith('browse:')), isEmpty);
  });
}
