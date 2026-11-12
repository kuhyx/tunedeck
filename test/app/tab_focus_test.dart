import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import '../support/rig.dart';

void main() {
  // IndexedStack keeps every tab alive: a focused Search field used to keep
  // focus (and the keyboard) after switching tabs, stealing input from the
  // next tab's own fields.
  testWidgets('leaving Search drops its text focus', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 915)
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
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.context, isNotNull);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.byIcon(Icons.library_music_outlined));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });
}
