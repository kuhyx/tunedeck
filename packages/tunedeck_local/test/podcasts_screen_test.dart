import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

void main() {
  late ScriptedBackend b;
  late DownloadsController c;
  final played = <Episode>[];

  setUp(() {
    b = ScriptedBackend();
    c = DownloadsController(b);
    played.clear();
  });

  Widget screen() =>
      PodcastsScreen(backend: b, downloads: c, onPlayEpisode: played.add);

  testWidgets('shows a spinner, then the empty state', (tester) async {
    await tester.pumpWidget(wrap(screen()));
    expect(find.byType(AppProgress), findsOneWidget);
    await tester.pump();
    await tester.pump();
    expect(find.byType(EmptyIcon), findsOneWidget);
  });

  testWidgets('load error shows message and retry', (tester) async {
    b.failing = {'rssSubscriptions'};
    await pumpScreen(tester, screen());
    expect(find.text('boom'), findsOneWidget);
    b.failing = {};
    await b.rssSubscribe('https://a.example/rss');
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Show at https://a.example/rss'), findsOneWidget);
  });

  testWidgets('refresh refetches every feed', (tester) async {
    await b.rssSubscribe('https://a.example/rss');
    await b.rssSubscribe('https://b.example/rss');
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Refresh all feeds'));
    await tester.pump();
    await tester.pump();
    expect(b.refreshed, ['https://a.example/rss', 'https://b.example/rss']);
    await tester.fling(
      find.text('Show at https://a.example/rss'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    expect(b.refreshed, hasLength(4));
  });

  testWidgets('refresh error is reported', (tester) async {
    await b.rssSubscribe('https://a.example/rss');
    await pumpScreen(tester, screen());
    b.failing = {'rssEpisodes'};
    await tester.tap(find.bySemanticsLabel('Refresh all feeds'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Failed: boom'), findsOneWidget);
  });

  testWidgets('opens a feed and reloads after unsubscribe', (tester) async {
    await b.rssSubscribe('https://a.example/rss');
    await pumpScreen(tester, screen());
    await tester.tap(find.text('Show at https://a.example/rss'));
    await tester.pumpAndSettle();
    expect(find.byType(FeedScreen), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Unsubscribe'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Confirm'));
    await tester.pumpAndSettle();
    expect(find.byType(FeedScreen), findsNothing);
    expect(find.byType(EmptyIcon), findsOneWidget);
  });

  testWidgets('add sheet subscribes by URL and reloads', (tester) async {
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Add podcast'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'https://n.example/rss');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(AddFeedSheet), findsNothing);
    expect(find.text('Show at https://n.example/rss'), findsOneWidget);
  });

  testWidgets('a 4K window gets more covers, not wider ones', (tester) async {
    tester.view
      ..physicalSize = const Size(3840, 2160)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await b.rssSubscribe('https://a.example/rss');
    await pumpScreen(tester, screen());
    await tester.pumpAndSettle();
    final tile = tester.getSize(find.byType(FeedTile).first);
    expect(tile.width, inInclusiveRange(200, 280));
  });

  testWidgets('feed artwork falls back to an icon', (tester) async {
    await pumpScreen(tester, const FeedArtwork(url: 'https://x.invalid/a'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.podcasts), findsOneWidget);
  });
}
