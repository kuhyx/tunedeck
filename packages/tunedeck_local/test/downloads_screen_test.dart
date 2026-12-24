import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

void main() {
  const tick = Duration(seconds: 1);
  const song = LocalTrack(
    path: '/m/s.m4a',
    title: 'Song',
    artist: 'Band',
    durationS: 200,
    source: TrackSource.youtube,
  );
  const song2 = LocalTrack(
    path: '/m/t.m4a',
    title: 'Tune',
    source: TrackSource.youtube,
  );
  const pod = LocalTrack(
    path: '/m/p.mp3',
    title: 'Talk',
    source: TrackSource.rss,
  );
  late ScriptedBackend b;
  late DownloadsController c;
  final plays = <(List<LocalTrack>, int)>[];

  setUp(() {
    b = ScriptedBackend(script: [running(0.25), doneJob]);
    c = DownloadsController(b);
    plays.clear();
  });

  Widget screen() => DownloadsScreen(
    backend: b,
    downloads: c,
    onPlayLocal: (q, i) => plays.add((q, i)),
  );

  /// Taps the in-progress chip and lets its sheet slide in.
  Future<void> openJobs(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('downloads-jobs')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('empty state when nothing is downloaded', (tester) async {
    await pumpScreen(tester, screen());
    expect(find.byType(EmptyIcon), findsOneWidget);
  });

  testWidgets('plays the shown list from the tapped row', (tester) async {
    b.files.addAll([song, pod, song2]);
    await pumpScreen(tester, screen());
    // No dates from this (old) core: unknowns sort last, ties by title.
    await tester.tap(find.text('Tune'));
    expect(plays.single.$1.map((t) => t.title), ['Song', 'Talk', 'Tune']);
    expect(plays.single.$2, 2);
    expect(find.text('Band · 3:20'), findsNothing);
    await tester.longPress(find.text('Song'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    expect(find.text('Band · 3:20'), findsOneWidget);
  });

  testWidgets('progress bar updates, then the file list reloads', (
    tester,
  ) async {
    await pumpScreen(tester, screen());
    await c.startEpisode(ep1);
    await tester.pump();
    await openJobs(tester);
    final bar = find.byType(LinearProgressIndicator);
    expect(tester.widget<LinearProgressIndicator>(bar).value, isNull);
    await tester.pump(tick);
    expect(tester.widget<LinearProgressIndicator>(bar).value, 0.25);
    expect(find.text('25%'), findsOneWidget);
    b.files.add(pod);
    await tester.pump(tick);
    await tester.pump();
    expect(bar, findsNothing);
    expect(find.text('Talk'), findsOneWidget);
    c.dispose();
  });

  testWidgets('failed job shows error, retry and dismiss', (tester) async {
    b.script = [failedJob];
    await pumpScreen(tester, screen());
    await c.startTrack('v', title: 'Clip');
    await tester.pump(tick);
    expect(find.text('HTTP 403'), findsNothing);
    await openJobs(tester);
    expect(find.text('HTTP 403'), findsOneWidget);
    b.script = [running(0.5)];
    await tester.tap(find.bySemanticsLabel('Retry download'));
    await tester.pump();
    expect(b.startCalls, 2);
    expect(find.text('HTTP 403'), findsNothing);
    await tester.pump(tick);
    b.script = [failedJob];
    await tester.pump(tick);
    // The sheet's drag handle is also labelled "Dismiss".
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pump();
    expect(find.text('Clip'), findsNothing);
    c.dispose();
  });

  testWidgets('list error with retry, and manual refresh', (tester) async {
    b.failing = {'downloadsList'};
    await pumpScreen(tester, screen());
    expect(find.text('boom'), findsOneWidget);
    b.failing = {};
    b.files.add(song);
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Song'), findsOneWidget);
    b.files.add(pod);
    await tester.tap(find.bySemanticsLabel('Refresh downloads'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Talk'), findsOneWidget);
  });

  testWidgets('stops listening after dispose', (tester) async {
    await pumpScreen(tester, screen());
    await tester.pumpWidget(const SizedBox());
    expect(c.hasListeners, isFalse);
  });
}
