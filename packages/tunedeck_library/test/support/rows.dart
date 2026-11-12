import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'harness.dart';

/// A list with only unliked fake-3 so like state is unambiguous.
Future<FlakyBackend> pumpRow(
  WidgetTester tester, {
  FlakyBackend? backend,
  Track? track,
  VoidCallback? onPlay,
  VoidCallback? onRemove,
}) async {
  final b = backend ?? FlakyBackend();
  await pumpApp(
    tester,
    TrackTile(
      backend: b,
      track: track ?? b.tracks[2],
      onPlay: onPlay ?? () {},
      onRemove: onRemove,
    ),
  );
  return b;
}

Future<void> openMenu(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('More'));
  await tester.pumpAndSettle();
}
