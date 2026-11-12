import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import '../support/fit_rig.dart';

/// 24 finished files `D 1`..`D 24`; new downloads stay at 40 %.
class _FilesBackend extends FakeBackend {
  _FilesBackend([this.count = 24]);

  final int count;

  @override
  Future<List<LocalTrack>> downloadsList() async => [
    for (var i = 1; i <= count; i++)
      LocalTrack(
        path: '/m/D $i.m4a',
        title: 'D $i',
        artist: 'Band',
        durationS: 200,
        source: TrackSource.youtube,
        sizeBytes: 1000000 * i,
        addedAt: DateTime.utc(2026, 10, i),
      ),
  ];

  static const _running = DownloadJob(
    jobId: 'j1',
    state: JobState.running,
    progress: 0.4,
  );

  @override
  Future<DownloadJob> downloadTrack(String videoId) async => _running;

  @override
  Future<DownloadJob> downloadStatus(String jobId) async => _running;
}

void main() {
  final file = RegExp(r'^D \d+$');

  /// Polls never fire: a started job stays where it is.
  DownloadsController frozen(Backend b) =>
      DownloadsController(b, timer: (_, _) => Timer(Duration.zero, () {}));

  Future<void> expectFits(FitRig rig) async {
    for (final s in rig.verticalScrollables(find.byType(DownloadsScreen))) {
      expect(s.position.maxScrollExtent, 0);
    }
    final tiles = rig.clearTiles(DownloadTile, file);
    expect(tiles.length, greaterThanOrEqualTo(9));
    expect(tiles.length, find.byType(DownloadTile).evaluate().length);
    final footer = find.text('24 files · 300 MB');
    expect(footer, findsOneWidget);
    expect(rig.tester.getRect(footer).bottom, lessThanOrEqualTo(rig.chromeTop));
    await rig.expectNoVerticalScroll(tiles);
  }

  testWidgets('downloads fit one screen: no vertical scroll, 9+ tiles and '
      'the footer clear of the mini player and nav bar', (tester) async {
    final rig = await FitRig.pump(tester, _FilesBackend(), 'Downloads');
    expect(find.byType(TextField), findsOneWidget);
    await expectFits(rig);
  });

  testWidgets('548 files (the phone) show a page counter, not dots', (
    tester,
  ) async {
    final rig = await FitRig.pump(tester, _FilesBackend(548), 'Downloads');
    final counter = find.byKey(const ValueKey<String>('fit-grid-page-counter'));
    expect(counter, findsOneWidget);
    expect(find.textContaining(RegExp(r'^1 / \d+$')), findsOneWidget);
    expect(
      rig.tester.getRect(counter).bottom,
      lessThanOrEqualTo(rig.chromeTop),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a running download keeps the fit; its chip opens progress', (
    tester,
  ) async {
    final backend = _FilesBackend();
    final jobs = frozen(backend);
    final rig = await FitRig.pump(
      tester,
      backend,
      'Downloads',
      downloads: jobs,
    );
    await jobs.startTrack('fake-1', title: 'Getting this');
    await tester.pumpAndSettle();
    await expectFits(rig);
    final progress = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(LinearProgressIndicator),
    );
    expect(find.text('Getting this'), findsNothing);
    final chip = find.byKey(const ValueKey('downloads-jobs'));
    expect(tester.getRect(chip).bottom, lessThanOrEqualTo(rig.chromeTop));
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('Getting this'), findsOneWidget);
    expect(progress, findsOneWidget);
  });

  testWidgets('selection mode does not move the tiles', (tester) async {
    final rig = await FitRig.pump(tester, _FilesBackend(), 'Downloads');
    final before = rig.clearTiles(DownloadTile, file);
    final rects = [for (final t in before) tester.getRect(t)];
    await tester.longPress(before.last);
    await tester.pumpAndSettle();
    final count = find.byKey(const Key('selected-count'));
    expect(tester.widget<Text>(count).data, '1');
    final after = rig.clearTiles(DownloadTile, file);
    expect([for (final t in after) tester.getRect(t)], rects);
  });

  testWidgets('tap plays the shown list from that file', (tester) async {
    final rig = await FitRig.pump(tester, _FilesBackend(), 'Downloads');
    // Newest first: D 24, D 23, D 22 ...
    await tester.tap(rig.clearTiles(DownloadTile, RegExp(r'^D 22$')).single);
    await tester.pumpAndSettle();
    expect(rig.player.entries, hasLength(24));
    expect(rig.player.index, 2);
  });

  testWidgets('a query narrows the tiles', (tester) async {
    final rig = await FitRig.pump(tester, _FilesBackend(), 'Downloads');
    await tester.enterText(find.byType(TextField), 'D 2');
    await tester.pumpAndSettle();
    expect(rig.clearTiles(DownloadTile, RegExp(r'^D 2$')), hasLength(1));
    expect(rig.clearTiles(DownloadTile, RegExp(r'^D 1$')), isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });
}
