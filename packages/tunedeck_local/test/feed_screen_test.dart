import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

void main() {
  const feed = Feed(url: 'https://a.example/rss', title: 'Show A');
  late ScriptedBackend b;
  late DownloadsController c;
  final played = <Episode>[];

  setUp(() {
    b = ScriptedBackend(script: [running(0.5)]);
    c = DownloadsController(b);
    played.clear();
  });

  Widget screen([Backend? backend]) => FeedScreen(
    backend: backend ?? b,
    feed: feed,
    downloads: c,
    onPlayEpisode: played.add,
  );

  test('newestFirst puts undated episodes last, stable', () {
    Episode e(String t, [int? day]) => Episode(
      guid: t,
      feedUrl: '',
      title: t,
      audioUrl: '',
      published: day == null ? null : DateTime.utc(2026, 1, day),
    );
    final out = newestFirst([e('x'), e('a', 1), e('y'), e('b', 2)]);
    expect(out.map((e) => e.title), ['b', 'a', 'x', 'y']);
  });

  testWidgets('lists episodes newest first with meta', (tester) async {
    await pumpScreen(tester, screen());
    final titles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((t) => (t.title! as Text).data);
    expect(titles, ['Episode 3', 'Episode 2', 'Episode 1']);
    expect(find.text('2026-10-03 · 30:00'), findsOneWidget);
  });

  testWidgets('play via tile and button', (tester) async {
    await pumpScreen(tester, screen());
    await tester.tap(find.text('Episode 3'));
    await tester.tap(find.bySemanticsLabel('Play').first);
    expect(played.map((e) => e.title), ['Episode 3', 'Episode 3']);
  });

  testWidgets('download starts a tracked job and toasts', (tester) async {
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Download').first);
    await tester.pump();
    expect(c.jobs.single.title, 'Episode 3');
    expect(find.text('Downloading "Episode 3"'), findsOneWidget);
    c.dispose();
  });

  testWidgets('download start failure is reported', (tester) async {
    b.failing = {'downloadStart'};
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Download').first);
    await tester.pump();
    expect(find.text('Download failed: boom'), findsOneWidget);
  });

  testWidgets('refresh refetches with refresh=true', (tester) async {
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Refresh feed'));
    await tester.pump();
    expect(b.refreshed, [feed.url]);
  });

  testWidgets('error then retry', (tester) async {
    b.failing = {'rssEpisodes'};
    await pumpScreen(tester, screen());
    expect(find.text('boom'), findsOneWidget);
    b.failing = {};
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Episode 1'), findsOneWidget);
  });

  testWidgets('empty feed shows the empty state', (tester) async {
    await pumpScreen(tester, screen(_Empty()));
    expect(find.byType(EmptyIcon), findsOneWidget);
  });

  testWidgets('cancel unsubscribe keeps the feed', (tester) async {
    await b.rssSubscribe(feed.url);
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Unsubscribe'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Cancel'));
    await tester.pumpAndSettle();
    expect(await b.rssSubscriptions(), hasLength(1));
  });

  testWidgets('unsubscribe failure is reported', (tester) async {
    b.failing = {'rssUnsubscribe'};
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Unsubscribe'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Unsubscribe failed: boom'), findsOneWidget);
  });

  test('formatting helpers', () {
    expect(formatDuration(null), '');
    expect(formatDuration(65), '1:05');
    expect(formatDuration(3723), '1:02:03');
    expect(joinMeta(['a', null, '', 'b']), 'a · b');
    expect(errorText(StateError('x')), 'Bad state: x');
  });
}

class _Empty extends FakeBackend {
  @override
  Future<List<Episode>> rssEpisodes(String u, {bool refresh = false}) async =>
      const [];
}
