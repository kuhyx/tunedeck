import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import '../support/rig.dart';

/// The Pixel's 1080 px at 2.625 dpr: six tabs of ~68.7 dp each.
const Size _phone = Size(412, 915);

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    tester.view
      ..physicalSize = _phone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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

  // textgate: the bar is icons only. Labels stay for screen readers but are
  // never painted, on any tab, and long-press shows no tooltip.
  testWidgets('no tab paints its label, selected or not', (tester) async {
    await pumpApp(tester);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.labelBehavior, NavigationDestinationLabelBehavior.alwaysHide);
    final destinations = tester
        .widgetList<NavigationDestination>(find.byType(NavigationDestination))
        .toList();
    expect(destinations, hasLength(6));
    for (final d in destinations) {
      expect(d.tooltip, isEmpty);
      await tester.tap(find.byIcon((d.icon as Icon).icon!));
      await tester.pumpAndSettle();
      final fades = tester
          .widgetList<FadeTransition>(
            find.ancestor(
              of: find.descendant(
                of: find.byType(NavigationBar),
                matching: find.text(d.label),
              ),
              matching: find.byType(FadeTransition),
            ),
          )
          .toList();
      expect(fades, isNotEmpty);
      expect(
        fades.any((f) => f.opacity.value == 0),
        isTrue,
        reason: '"${d.label}" is painted',
      );
      // An empty message is Flutter's "no tooltip": long-press shows nothing.
      final tips = tester.widgetList<Tooltip>(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.byType(Tooltip),
        ),
      );
      expect(tips.every((t) => (t.message ?? '').isEmpty), isTrue);
    }
  });
}
