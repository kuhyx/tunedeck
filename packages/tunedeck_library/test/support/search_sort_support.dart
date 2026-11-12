/// Shared drivers for the search sort/anchor widget tests.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'harness.dart';

/// Searches [query] and opens the YouTube tab; [size] (logical px, ratio 1)
/// defaults to tall enough for every fake row with its two-line subtitle.
Future<FlakyBackend> youtubeFor(
  WidgetTester tester,
  String query, {
  FlakyBackend? backend,
  Size? size = const Size(800, 1400),
}) async {
  if (size != null) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  final b = backend ?? FlakyBackend();
  await pumpApp(
    tester,
    SearchScreen(backend: b, onPlayTracks: (_, _) {}, debounce: Duration.zero),
  );
  await tester.enterText(find.byType(TextField), query);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.smart_display));
  await tester.pumpAndSettle();
  return b;
}

/// The option chip for [menu] ("Sort"), found by its key: the chip paints
/// an icon and the current choice, never the menu's name.
Finder menuChip(String menu) => find.byKey(ValueKey('option-menu-$menu'));

/// The current choice painted on [menu]'s chip.
Finder chipShows(String menu, String choice) =>
    find.descendant(of: menuChip(menu), matching: find.text(choice));

/// Opens [menu] and picks [option]. [menu] reads "Sort: Relevance": the
/// part before the colon names the chip, the part after is checked as
/// the choice it shows before the tap.
Future<void> pick(WidgetTester tester, String menu, String option) async {
  final [name, shown] = menu.split(': ');
  expect(chipShows(name, shown), findsOneWidget);
  await tester.ensureVisible(menuChip(name));
  await tester.pumpAndSettle();
  await tester.tap(menuChip(name));
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

List<String> titles(WidgetTester tester) => [
  for (final t in tester.widgetList<TrackTile>(find.byType(TrackTile)))
    t.track.title,
];

/// A paged fake row whose view count is [i].
Track sortRow(int i) => Track(videoId: 'p-$i', title: 'P $i', viewCount: i);
