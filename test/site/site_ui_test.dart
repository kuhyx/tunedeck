import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck/site/library.dart';
import 'package:tunedeck/site/site_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';
import 'memory_storage.dart';

PickedFile picked(String name, String content) => (
  name: name,
  read: () async => Uint8List.fromList(utf8.encode(content)),
  seconds: () async => 2,
);

void main() {
  testWidgets('add a file, play, save the queue, see lyrics', (tester) async {
    final library = await SiteLibrary.open(MemoryStorage());
    final backend = JsonBackend(library);
    final player = fakePlayer(backend, youtube: false);
    // Files added within one second sort by name and only the first ones are on
    // screen, so this name comes before the samples.
    var picks = [picked('Ace.mp3', 'x'), picked('Ace.lrc', 'ace words')];
    await tester.pumpWidget(
      SiteApp(
        library: library,
        backend: backend,
        player: player,
        pickFiles: ({required folder}) async => picks,
        canPickFolder: true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add files'));
    await tester.pumpAndSettle();
    final added = library.tracks.last;
    expect(library.lyricsOf(added.path), 'ace words');

    await tester.tap(find.text('Ace').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mini-player')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Lyrics'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Open lyrics file'), findsOneWidget);
    picks = [picked('any.txt', 'new words')];
    await tester.tap(find.byTooltip('Open lyrics file'));
    await tester.pumpAndSettle();
    expect(find.text('new words'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Save-queue'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Road');
    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();
    expect(library.playlists.last.name, 'Road');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.queue_music).last);
    await tester.pumpAndSettle();
    expect(find.text('Road'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete playlist').last);
    await tester.pumpAndSettle();
    expect(find.text('Road'), findsNothing);

    picks = [picked('cover.jpg', 'x')];
    await tester.tap(find.byIcon(Icons.library_music));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add folder'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a deleted file leaves the queue', (tester) async {
    final library = await SiteLibrary.open(MemoryStorage());
    final backend = JsonBackend(library);
    final player = fakePlayer(backend, youtube: false);
    await tester.pumpWidget(
      SiteApp(
        library: library,
        backend: backend,
        player: player,
        pickFiles: ({required folder}) async => const [],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kettle Song'));
    await tester.pumpAndSettle();
    expect(player.items, hasLength(3));
    await player.toggleShuffle();
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Night Tram'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Confirm'));
    await tester.pumpAndSettle();

    expect([
      for (final t in library.tracks) t.title,
    ], isNot(contains('Night Tram')));
    expect([
      for (final i in player.items) (i as LocalItem).track.title,
    ], unorderedEquals(['Kettle Song', 'Paper Boats']));
  });
}
