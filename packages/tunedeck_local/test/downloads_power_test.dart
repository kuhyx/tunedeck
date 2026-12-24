import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

LocalTrack file(
  String title, {
  required int size,
  required int day,
  TrackSource source = TrackSource.youtube,
  String? album,
  int? dur,
}) => LocalTrack(
  path: '/m/$title',
  title: title,
  source: source,
  album: album,
  sizeBytes: size,
  durationS: dur,
  addedAt: DateTime.utc(2026, 10, day),
);

void main() {
  late ScriptedBackend b;
  late DownloadsController c;
  final plays = <(List<LocalTrack>, int)>[];
  final song = file('Song', size: 5000000, day: 1, album: 'LP', dur: 200);
  final clip = file('Clip', size: 80000000, day: 3);
  final talk = file(
    'Talk',
    size: 300000000,
    day: 2,
    source: TrackSource.rss,
    dur: 3600,
  );

  setUp(() {
    b = ScriptedBackend()..files.addAll([song, clip, talk]);
    c = DownloadsController(b);
    plays.clear();
  });

  Widget screen() => DownloadsScreen(
    backend: b,
    downloads: c,
    onPlayLocal: (q, i) => plays.add((q, i)),
  );

  List<String> shown(WidgetTester tester) => [
    for (final tile in tester.widgetList<DownloadTile>(
      find.byType(DownloadTile),
    ))
      tile.track.title,
  ];

  Future<void> sortBy(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel('Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  /// Selects [title] alone and opens its details sheet.
  Future<void> details(WidgetTester tester, String title) async {
    await tester.longPress(find.text(title));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
  }

  // The selection bar's count (a bare number, textgate).
  Finder selected(int n) => find.byWidgetPredicate(
    (w) => w is Text && w.key == const Key('selected-count') && w.data == '$n',
  );

  final sheetDelete = find.descendant(
    of: find.byType(BottomSheet),
    matching: find.byIcon(Icons.delete_outline),
  );

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
  }

  testWidgets('newest first, size in the details, footer totals', (
    tester,
  ) async {
    await pumpScreen(tester, screen());
    expect(shown(tester), ['Clip', 'Talk', 'Song']);
    expect(find.text('3 files · 385 MB'), findsOneWidget);
    await tester.tap(find.text('Talk'));
    expect(plays.single.$1.map((t) => t.title), ['Clip', 'Talk', 'Song']);
    expect(plays.single.$2, 1);
    expect(find.textContaining('80.0 MB'), findsNothing);
    await details(tester, 'Clip');
    final meta = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.textContaining('80.0 MB'),
    );
    expect(meta, findsOneWidget);
  });

  testWidgets('sort by size, then flip the direction', (tester) async {
    await pumpScreen(tester, screen());
    await sortBy(tester, 'Size');
    expect(shown(tester), ['Talk', 'Clip', 'Song']);
    await tester.tap(find.bySemanticsLabel('Descending'));
    await tester.pump();
    expect(shown(tester), ['Song', 'Clip', 'Talk']);
    expect(find.bySemanticsLabel('Ascending'), findsOneWidget);
  });

  testWidgets('kind chips filter and the footer follows', (tester) async {
    await pumpScreen(tester, screen());
    await tester.tap(find.widgetWithText(FilterChip, 'Podcast'));
    await tester.pump();
    expect(shown(tester), ['Talk']);
    expect(find.text('1 file · 300 MB'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'YT Music'));
    await tester.pump();
    expect(shown(tester), ['Talk', 'Song']);
  });

  testWidgets('query filters; a bad term shows an inline error', (
    tester,
  ) async {
    await pumpScreen(tester, screen());
    await search(tester, 'size>50M dur>1m');
    expect(shown(tester), ['Talk']);
    await search(tester, 'size>lots clip');
    expect(find.textContaining('size: expected a size'), findsOneWidget);
    expect(shown(tester), ['Clip']);
    await search(tester, 'nothing-matches-this');
    expect(shown(tester), hasLength(1));
    await search(tester, 'size>900G');
    expect(find.bySemanticsLabel('No downloads match'), findsOneWidget);
    expect(find.text('0 files · 0 B'), findsOneWidget);
  });

  testWidgets('select, select all shown, one confirmed bulk delete', (
    tester,
  ) async {
    await pumpScreen(tester, screen());
    await tester.longPress(find.text('Clip'));
    await tester.pump();
    expect(selected(1), findsOneWidget);
    await tester.tap(find.text('Song'));
    await tester.pump();
    expect(plays, isEmpty);
    expect(selected(2), findsOneWidget);
    await tester.tap(find.text('Song'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Select all shown'));
    await tester.pump();
    expect(selected(3), findsOneWidget);
    await search(tester, 'src:yt');
    expect(selected(1), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Delete selected'));
    await tester.pumpAndSettle();
    // Count and size, as numbers, in the confirmation.
    expect(find.bySemanticsLabel('Delete 1 file'), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    expect(find.descendant(of: dialog, matching: find.text('1')), findsOne);
    expect(
      find.descendant(of: dialog, matching: find.text('80.0 MB')),
      findsOne,
    );
    await tester.tap(find.bySemanticsLabel('Confirm'));
    await tester.pumpAndSettle();
    expect(b.deleteCalls, [
      ['/m/Clip'],
    ]);
    expect(find.text('Deleted 1 file, freed 80.0 MB'), findsOneWidget);
    await search(tester, '');
    expect(shown(tester), ['Talk', 'Song']);
    expect(find.byKey(const Key('selected-count')), findsNothing);
  });

  testWidgets('details delete asks first; cancel keeps the file', (
    tester,
  ) async {
    await pumpScreen(tester, screen());
    await details(tester, 'Song');
    await tester.tap(sheetDelete);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Delete 1 file'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Cancel'));
    await tester.pumpAndSettle();
    expect(b.deleteCalls, isEmpty);
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    await tester.tap(sheetDelete);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Confirm'));
    await tester.pumpAndSettle();
    expect(b.deleteCalls, [
      ['/m/Song'],
    ]);
    expect(shown(tester), ['Clip', 'Talk']);
  });

  testWidgets('a failed delete says so and keeps the list', (tester) async {
    b.failing = {'deleteLocal'};
    await pumpScreen(tester, screen());
    await tester.longPress(find.text('Clip'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Delete selected'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Confirm'));
    await tester.pumpAndSettle();
    expect(find.textContaining('boom'), findsOneWidget);
    expect(shown(tester), ['Clip', 'Talk', 'Song']);
  });

  testWidgets('view is saved and restored on the next visit', (tester) async {
    await pumpScreen(tester, screen());
    await sortBy(tester, 'Size');
    await tester.tap(find.widgetWithText(FilterChip, 'YouTube'));
    await search(tester, 'clip');
    await tester.pump(const Duration(seconds: 1));
    expect(b.savedView, {
      'query': 'clip',
      'sort': 'size',
      'desc': true,
      'kinds': ['youtube'],
    });
    await tester.pumpWidget(const SizedBox());
    await pumpScreen(tester, screen());
    expect(shown(tester), ['Clip']);
    expect(find.text('clip'), findsOneWidget);
  });

  testWidgets('a broken saved view falls back to the default', (tester) async {
    b.savedView = const {'sort': 'nope', 'kinds': 'x'};
    await pumpScreen(tester, screen());
    expect(shown(tester), ['Clip', 'Talk', 'Song']);
  });
}
