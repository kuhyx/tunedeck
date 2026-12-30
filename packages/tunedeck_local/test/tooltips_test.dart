import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

/// textgate: a tooltip is one word (no whitespace or sentence punctuation).
final _oneWord = RegExp(r'^[^\s.!?,;:]{1,20}$');

/// Every icon button and menu field on screen names its icon in one word.
void _expectOneWordTooltips(WidgetTester tester) {
  final tips = [
    for (final b in tester.widgetList<IconButton>(find.byType(IconButton)))
      b.tooltip,
    for (final m in tester.widgetList(
      find.byWidgetPredicate((w) => w is AppMenuField),
    ))
      (m as AppMenuField).tooltip,
  ];
  expect(tips, isNotEmpty);
  for (final t in tips) {
    expect(t, matches(_oneWord));
  }
}

void _expectTooltips(List<String> words) {
  for (final w in words) {
    expect(find.byTooltip(w), findsWidgets, reason: w);
  }
}

void main() {
  const feed = Feed(url: 'https://a.example/rss', title: 'Show A');
  const song = LocalTrack(
    path: '/m/s.m4a',
    title: 'Song',
    source: TrackSource.youtube,
  );
  late ScriptedBackend b;
  late DownloadsController c;

  setUp(() {
    b = ScriptedBackend(script: [running(0.5)]);
    c = DownloadsController(b);
  });

  testWidgets('downloads: toolbar, search, selection and failed jobs', (
    tester,
  ) async {
    b
      ..files.add(song)
      ..script = [failedJob];
    final settings = SettingsController(b);
    await pumpScreen(
      tester,
      DownloadsScreen(
        backend: b,
        downloads: c,
        settings: settings,
        onPlayLocal: (_, _) {},
      ),
    );
    _expectTooltips(['Auto-download', 'Refresh', 'Sort']);
    _expectOneWordTooltips(tester);
    await tester.enterText(find.byType(TextField), 'So');
    await tester.pump();
    _expectTooltips(['Clear']);
    await tester.longPress(find.text('Song'));
    await tester.pump();
    _expectTooltips(['Deselect', 'Details', 'Select-all', 'Delete']);
    _expectOneWordTooltips(tester);
    await tester.tap(find.byTooltip('Deselect'));
    await tester.pump();
    await c.startTrack('v', title: 'Clip');
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const ValueKey('downloads-jobs')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    _expectTooltips(['Retry', 'Dismiss']);
    c.dispose();
  });

  testWidgets('icon-only chip, switch rows and add-feed modes', (tester) async {
    b.script = [running(0.5)];
    await pumpScreen(tester, Scaffold(body: JobsChip(downloads: c)));
    await c.startTrack('v', title: 'Clip');
    await tester.pump();
    _expectTooltips(['Downloading']);
    final settings = SettingsController(b);
    await pumpScreen(
      tester,
      Scaffold(
        body: ListView(
          children: [
            // The sponsor section is tall: the lazy list must build both.
            AutoDownloadTile(settings: settings),
            SponsorBlockSettings(settings: settings),
          ],
        ),
      ),
    );
    _expectTooltips(['SponsorBlock', 'Auto-download']);
    await pumpScreen(tester, Scaffold(body: AddFeedSheet(backend: b)));
    _expectTooltips(['RSS', 'Search']);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('feed: episode and app bar actions, confirm dialog', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      FeedScreen(backend: b, feed: feed, downloads: c, onPlayEpisode: (_) {}),
    );
    _expectTooltips(['Play', 'Download', 'Refresh', 'Unsubscribe']);
    _expectOneWordTooltips(tester);
    await tester.tap(find.byTooltip('Unsubscribe'));
    await tester.pumpAndSettle();
    _expectTooltips(['Cancel', 'Confirm']);
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('podcasts: app bar, then the load error', (tester) async {
    Widget screen() =>
        PodcastsScreen(backend: b, downloads: c, onPlayEpisode: (_) {});
    await pumpScreen(tester, screen());
    _expectTooltips(['Add', 'Refresh']);
    _expectOneWordTooltips(tester);
    await tester.pumpWidget(const SizedBox());
    b.failing = {'rssSubscriptions'};
    await pumpScreen(tester, screen());
    _expectTooltips(['Retry', 'Copy']);
  });

  testWidgets('settings: long-press shows the one-word tooltip', (
    tester,
  ) async {
    await pumpScreen(tester, SettingsScreen(backend: b, onLogin: () async {}));
    _expectTooltips(['Update', 'Logout']);
    expect(find.text('Logout'), findsNothing);
    await tester.longPress(find.byTooltip('Logout'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Logout'), findsOneWidget);
    // Let the tooltip's dismiss timer run out.
    await tester.pump(const Duration(seconds: 2));
  });
}
