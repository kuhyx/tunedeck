import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

void main() {
  late FakeBackend backend;
  late PlayerController player;

  Future<QueueActions> pumpApp(
    WidgetTester tester, {
    bool youtube = true,
  }) async {
    backend = FakeBackend(youtubeAvailable: youtube);
    player = fakePlayer(backend, youtube: youtube);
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
        youtubeAvailable: youtube,
      ),
    );
    await tester.pumpAndSettle();
    return tester.widget<QueueActions>(find.byType(QueueActions));
  }

  List<String?> order() => [for (final e in player.entries) e.item.videoId];

  testWidgets('the track sheet queue entries drive the one player', (
    tester,
  ) async {
    final queue = await pumpApp(tester);
    await player.playItems([YoutubeItem(backend.tracks[0])]);
    await queue.addToQueue(backend.tracks[1]);
    await queue.playNext(backend.tracks[2]);
    expect(order(), ['fake-1', 'fake-3', 'fake-2']);

    // "Start radio" from a Home tile's sheet (long-press) replaces the queue.
    final title = find.descendant(
      of: find.byType(HomeScreen),
      matching: find.text(backend.tracks[0].title),
    );
    await tester.longPress(
      find.ancestor(of: title.first, matching: find.byType(Stack)).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Start radio'));
    await tester.pumpAndSettle();
    expect(player.radioActive, isTrue);
    expect(backend.radioCalls.first.$1, player.entries.first.item.videoId);
    expect(player.index, 0);
  });

  testWidgets('a radio failure is a snackbar on the screen', (tester) async {
    final queue = await pumpApp(tester);
    backend.radioError = const BackendException(ErrorCode.network, 'down');
    final context = tester.element(find.byType(Scaffold).first);
    await queue.startRadio!(context, backend.tracks[0]);
    await tester.pump();
    expect(find.text('down'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10)); // snackbar times out
    await tester.pumpAndSettle();
  });

  testWidgets('no YouTube: queue entries but no radio', (tester) async {
    final queue = await pumpApp(tester, youtube: false);
    expect(queue.startRadio, isNull);
    expect(queue.updateShouldNotify(queue), isFalse);
  });
}
