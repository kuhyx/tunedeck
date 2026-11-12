import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

/// Refreshing one feed hits the blocked network; cached reads still work.
class _OneFeedDown extends ScriptedBackend {
  _OneFeedDown(this.down);

  /// The feed whose refetch fails.
  final String down;

  /// When set, every refetch fails.
  bool allDown = false;

  @override
  Future<List<Episode>> rssEpisodes(
    String feedUrl, {
    bool refresh = false,
  }) async {
    if (refresh && (allDown || feedUrl == down)) throw blockedError;
    return super.rssEpisodes(feedUrl, refresh: refresh);
  }
}

void main() {
  const a = 'https://a.example/rss';
  const z = 'https://z.example/rss';
  late _OneFeedDown b;
  late DownloadsController c;

  setUp(() {
    b = _OneFeedDown(a);
    c = DownloadsController(b);
  });

  testWidgets('one failed feed refresh keeps the list, the rest refresh', (
    tester,
  ) async {
    await b.rssSubscribe(a);
    await b.rssSubscribe(z);
    await pumpScreen(
      tester,
      PodcastsScreen(backend: b, downloads: c, onPlayEpisode: (_) {}),
    );
    b.refreshed.clear();
    await tester.tap(find.bySemanticsLabel('Refresh all feeds'));
    await tester.pump();
    await tester.pump();
    expect(b.refreshed, [z], reason: 'the failure does not stop the others');
    expect(
      find.text('Refresh failed for 1 of 2 feeds: $networkBlockedText'),
      findsOneWidget,
    );
    expect(find.text('Show at $a'), findsOneWidget);
    expect(find.text('Show at $z'), findsOneWidget);
  });

  testWidgets('an unreadable list on refresh keeps the shown one', (
    tester,
  ) async {
    await b.rssSubscribe(a);
    await pumpScreen(
      tester,
      PodcastsScreen(backend: b, downloads: c, onPlayEpisode: (_) {}),
    );
    b
      ..failure = blockedError
      ..failing = {'rssSubscriptions'};
    await tester.tap(find.bySemanticsLabel('Refresh all feeds'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Refresh failed: $networkBlockedText'), findsOneWidget);
    expect(find.text('Show at $a'), findsOneWidget);
    expect(find.bySemanticsLabel('Retry'), findsNothing);
  });

  testWidgets('a failed feed refresh keeps the cached episodes', (
    tester,
  ) async {
    b.allDown = true;
    await pumpScreen(
      tester,
      FeedScreen(
        backend: b,
        feed: const Feed(url: a, title: 'Show A'),
        downloads: c,
        onPlayEpisode: (_) {},
      ),
    );
    expect(find.text('Episode 1'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Refresh feed'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Episode 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Retry'), findsNothing);
    expect(find.text('Refresh failed: $networkBlockedText'), findsOneWidget);
  });

  testWidgets('a failed local load retries when the app resumes', (
    tester,
  ) async {
    keepResumed(tester);
    await b.rssSubscribe(a);
    b
      ..failure = blockedError
      ..failing = {'rssSubscriptions'};
    await pumpScreen(
      tester,
      PodcastsScreen(backend: b, downloads: c, onPlayEpisode: (_) {}),
    );
    expect(find.text(networkBlockedText), findsOneWidget);
    b.failing = {};
    resumeApp(tester);
    await tester.pump();
    await tester.pump();
    expect(find.text('Show at $a'), findsOneWidget);
  });
}
