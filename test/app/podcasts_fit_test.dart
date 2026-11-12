import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import '../support/fit_rig.dart';

/// 24 feeds `F 1`..`F 24` by `Author n`; refreshes are counted.
class _FeedsBackend extends FakeBackend {
  int refreshes = 0;

  @override
  Future<List<Feed>> rssSubscriptions() async => [
    for (var i = 1; i <= 24; i++)
      Feed(url: 'https://f$i.example/rss', title: 'F $i', author: 'Author $i'),
  ];

  @override
  Future<List<Episode>> rssEpisodes(
    String feedUrl, {
    bool refresh = false,
  }) async {
    if (refresh) refreshes++;
    return super.rssEpisodes(feedUrl, refresh: refresh);
  }
}

void main() {
  final feed = RegExp(r'^F \d+$');
  Finder tile(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(FeedTile));

  testWidgets('podcasts fit one screen: no vertical scroll, 9+ tiles clear '
      'of the mini player, nav bar and add button', (tester) async {
    final rig = await FitRig.pump(tester, _FeedsBackend(), 'Podcasts');
    final vertical = rig.verticalScrollables(find.byType(PodcastsScreen));
    expect(vertical, isNotEmpty, reason: 'pull to refresh needs one');
    for (final s in vertical) {
      expect(s.position.maxScrollExtent, 0);
    }
    final tiles = rig.clearTiles(FeedTile, feed);
    expect(tiles.length, greaterThanOrEqualTo(9));
    // Every tile on the first page is clear, the last row included.
    expect(tiles.length, find.byType(FeedTile).evaluate().length);
    await rig.expectNoVerticalScroll(tiles);
    expect(find.bySemanticsLabel('Add podcast'), findsOneWidget);
  });

  testWidgets('swipe for more, tap opens, long-press shows the author', (
    tester,
  ) async {
    final rig = await FitRig.pump(tester, _FeedsBackend(), 'Podcasts');
    final next = 'F ${rig.clearTiles(FeedTile, feed).length + 1}';
    expect(rig.clearTiles(FeedTile, RegExp('^$next\$')), isEmpty);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(rig.clearTiles(FeedTile, RegExp('^$next\$')), hasLength(1));
    await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Author 2'), findsNothing);
    await tester.longPress(tile('F 2'));
    await tester.pumpAndSettle();
    expect(find.text('Author 2'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.byType(FeedScreen), findsOneWidget);
    expect(find.text('F 2'), findsWidgets);
  });

  testWidgets('pull down refreshes every feed', (tester) async {
    final backend = _FeedsBackend();
    await FitRig.pump(tester, backend, 'Podcasts');
    await tester.fling(tile('F 1'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(backend.refreshes, 24);
  });
}
