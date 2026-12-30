import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

const _id = FakeBackend.channelId;

Future<List<(List<Track>, int)>> pumpChannel(
  WidgetTester tester,
  FlakyBackend b, {
  bool settle = true,
}) async {
  final played = <(List<Track>, int)>[];
  await pumpApp(
    tester,
    ChannelScreen(
      backend: b,
      channelId: _id,
      onPlayTracks: (q, i) => played.add((q, i)),
    ),
  );
  // The paging spinner never settles while a next page is pending.
  settle ? await tester.pumpAndSettle() : await tester.pump();
  return played;
}

List<String> channelCalls(FlakyBackend b) =>
    b.calls.where((c) => c.startsWith('channel:')).toList();

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(Tab, label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('videos: first page, then the next one as the end shows', (
    tester,
  ) async {
    final b = FlakyBackend();
    final played = await pumpChannel(tester, b);
    expect(channelCalls(b), ['channel:$_id/videos/0', 'channel:$_id/videos/1']);
    expect(find.text('Fake Channel'), findsOneWidget); // title from page 0
    expect(find.byType(TrackTile), findsNWidgets(5));
    expect(find.byType(AppProgress), findsNothing);
    await tester.tap(find.text('Fake song 4'));
    expect((played.single.$2, played.single.$1.length), (3, 5));
  });

  testWidgets('a long page loads the next one only when scrolled to', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final b = FlakyBackend();
    await pumpChannel(tester, b, settle: false);
    await tester.pump();
    expect(channelCalls(b), ['channel:$_id/videos/0']);
    expect(find.byType(AppProgress), findsNothing); // offscreen
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump();
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump();
    expect(channelCalls(b), ['channel:$_id/videos/0', 'channel:$_id/videos/1']);
    expect(find.text('Fake song 5'), findsOneWidget);
  });

  testWidgets('a failed next page keeps the list and retries', (tester) async {
    final b = FlakyBackend()..failures['channel:$_id/videos/1'] = networkDown;
    await pumpChannel(tester, b);
    expect(find.byType(TrackTile), findsNWidgets(3));
    expect(find.bySemanticsLabel('Retry'), findsOneWidget);
    b.failures.clear();
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(TrackTile), findsNWidgets(5));
    expect(find.bySemanticsLabel('Retry'), findsNothing);
  });

  testWidgets('first page error shows the error view', (tester) async {
    final b = FlakyBackend()..failures['channel'] = networkDown;
    await pumpChannel(tester, b);
    expect(find.byIcon(Icons.wifi_off), findsOneWidget);
  });

  testWidgets('live tab marks live-now items', (tester) async {
    final b = FlakyBackend();
    await pumpChannel(tester, b);
    await openTab(tester, 'Live');
    expect(channelCalls(b).last, 'channel:$_id/live/0');
    expect(find.text('LIVE'), findsOneWidget);
  });

  testWidgets('playlists tab opens a yt_playlist collection', (tester) async {
    final b = FlakyBackend();
    await pumpChannel(tester, b);
    await openTab(tester, 'Playlists');
    await tester.tap(find.text('Fake YouTube playlist'));
    await tester.pumpAndSettle();
    expect(b.calls.last, 'browse:PL-fake-yt/ytPlaylist');
    expect(find.byType(TrackTile), findsNWidgets(5));
  });

  testWidgets('an empty tab says so', (tester) async {
    await pumpChannel(tester, FlakyBackend()..empty = true);
    expect(find.bySemanticsLabel('Nothing here yet'), findsOneWidget);
  });

  testWidgets('scrolling after a failed page does not silently retry', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 300)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final b = FlakyBackend()..failures['channel:$_id/videos/1'] = networkDown;
    await pumpChannel(tester, b, settle: false);
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump();
    await tester.pump();
    b.failures.clear();
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pump();
    await tester.pump();
    expect(channelCalls(b), hasLength(2));
    expect(find.bySemanticsLabel('Retry'), findsOneWidget);
  });
}
