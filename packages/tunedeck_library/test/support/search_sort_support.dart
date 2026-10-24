/// Shared drivers for the search sort/anchor widget tests.
library;

import 'package:flutter/material.dart';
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
  await tester.tap(find.text('YouTube'));
  await tester.pumpAndSettle();
  return b;
}

Future<void> pick(WidgetTester tester, String menu, String option) async {
  await tester.ensureVisible(find.text(menu));
  await tester.pumpAndSettle();
  await tester.tap(find.text(menu));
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
