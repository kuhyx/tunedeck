import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

const _album = Collection(
  browseId: 'MPRE-fake',
  kind: CollectionKind.album,
  title: 'Fake album',
);

Future<void> pumpCollection(
  WidgetTester tester,
  FlakyBackend b, {
  Collection collection = _album,
}) => pumpApp(
  tester,
  CollectionScreen(backend: b, collection: collection, onPlayTracks: (_, _) {}),
);

void main() {
  testWidgets('lists the tracks of a collection', (tester) async {
    await pumpCollection(tester, FlakyBackend());
    expect(find.text('Fake song 1'), findsOneWidget);
    expect(find.text('Fake album'), findsOneWidget);
  });

  testWidgets('empty collection names its kind', (tester) async {
    await pumpCollection(
      tester,
      FlakyBackend()..emptyPlaylist = true,
      collection: const Collection(
        browseId: 'PL1',
        kind: CollectionKind.playlist,
        title: 'Someone',
      ),
    );
    expect(find.bySemanticsLabel('Nothing to play here'), findsOneWidget);
  });

  testWidgets('youtube_unavailable', (tester) async {
    await pumpCollection(tester, FlakyBackend(youtubeAvailable: false));
    expect(
      find.bySemanticsLabel('YouTube unavailable on this device'),
      findsOneWidget,
    );
  });

  testWidgets('every kind has a distinct icon in its tile', (tester) async {
    for (final (kind, icon) in [
      (CollectionKind.album, Icons.album),
      (CollectionKind.artist, Icons.person),
      (CollectionKind.playlist, Icons.queue_music),
      (CollectionKind.podcast, Icons.podcasts),
      (CollectionKind.channel, Icons.subscriptions),
      (CollectionKind.ytPlaylist, Icons.playlist_play),
    ]) {
      await pumpApp(
        tester,
        CollectionTile(
          backend: FlakyBackend(),
          collection: Collection(
            browseId: 'x',
            kind: kind,
            title: 'T',
            subtitle: 'S',
          ),
          onPlayTracks: (_, _) {},
        ),
      );
      expect(find.byIcon(icon), findsOneWidget);
    }
  });

  testWidgets('a YouTube playlist names itself when empty', (tester) async {
    await pumpCollection(
      tester,
      FlakyBackend()..emptyPlaylist = true,
      collection: const Collection(
        browseId: 'PLyt',
        kind: CollectionKind.ytPlaylist,
        title: 'Uploads',
      ),
    );
    expect(find.bySemanticsLabel('Nothing to play here'), findsOneWidget);
  });
}
