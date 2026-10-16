import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import '../support/rig.dart';

/// The Pixel's 1080 px at 2.625 dpr: six tabs of ~68.7 dp each.
const Size _phone = Size(412, 915);

void main() {
  Future<void> pumpApp(WidgetTester tester, double textScale) async {
    tester.view
      ..physicalSize = _phone
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final backend = FakeBackend(loggedIn: false);
    final player = fakePlayer(backend);
    final downloads = DownloadsController(backend);
    addTearDown(() async {
      downloads.dispose();
      player.dispose();
      await player.handler.dispose();
    });
    await tester.pumpWidget(
      TunedeckApp(
        backend: backend,
        player: player,
        downloads: downloads,
        youtubeAvailable: true,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inBar(String label) => find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );

  /// Lines the bar's [label] is laid out on.
  int lines(WidgetTester tester, String label) {
    final paragraph = tester.renderObject<RenderParagraph>(inBar(label));
    final oneLine = TextPainter(
      text: paragraph.text,
      textScaler: paragraph.textScaler,
      textDirection: TextDirection.ltr,
    )..layout();
    addTearDown(oneLine.dispose);
    return (paragraph.size.height / oneLine.height).round();
  }

  for (final scale in [1.0, 1.3]) {
    testWidgets('every selected tab label stays on one line at x$scale', (
      tester,
    ) async {
      await pumpApp(tester, scale);
      final labels = [
        for (final d in tester.widgetList<NavigationDestination>(
          find.byType(NavigationDestination),
        ))
          d.label,
      ];
      expect(labels, hasLength(6));
      for (final label in labels) {
        await tester.tap(inBar(label));
        await tester.pumpAndSettle();
        expect(lines(tester, label), 1, reason: '"$label" wraps');
        expect(tester.takeException(), isNull);
      }
    });
  }
}
