import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

typedef Played = ({List<Track> queue, int index});

Future<List<Played>> pumpArtist(
  WidgetTester tester,
  FlakyBackend b, {
  String artistId = FakeBackend.artistId,
}) async {
  final played = <Played>[];
  tester.view
    ..physicalSize = const Size(800, 3000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpApp(
    tester,
    ArtistScreen(
      backend: b,
      artistId: artistId,
      onPlayTracks: (q, i) => played.add((queue: q, index: i)),
    ),
  );
  return played;
}

/// Same artist page, but with a thumbnail URL.
class _ThumbBackend extends FlakyBackend {
  @override
  Future<ArtistPage> artist(String artistId) async {
    final p = await super.artist(artistId);
    return ArtistPage(
      id: p.id,
      name: p.name,
      thumbnail: 'http://localhost/artist.jpg',
      subscribers: p.subscribers,
      sections: p.sections,
    );
  }
}

Finder showAll(String section) => find.descendant(
  of: find.byKey(ValueKey('artist-section-$section')),
  matching: find.bySemanticsLabel('Show all'),
);

void main() {
  _channelFallbackTests();
  testWidgets('header and every shelf, collabs header despite no preview', (
    tester,
  ) async {
    final b = FlakyBackend();
    await pumpArtist(tester, b);
    expect(b.calls, ['artist:${FakeBackend.artistId}']);
    expect(find.text('Fake Artist'), findsWidgets);
    expect(find.text('1.2M subscribers'), findsOneWidget);
    for (final title in [
      'Songs',
      'Albums',
      'Singles & EPs',
      'Videos',
      'Playlists',
      'Fans also like',
      'Collaborations',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(showAll('songs'), findsOneWidget);
    expect(find.byTooltip('All'), findsWidgets);
    expect(showAll('collabs'), findsOneWidget);
    expect(showAll('albums'), findsNothing);
    expect(find.text('Fake album'), findsOneWidget);
    expect(find.text('Other Artist'), findsOneWidget);
  });

  testWidgets('a thumbnail becomes the avatar; a failed load is swallowed', (
    tester,
  ) async {
    await pumpArtist(tester, _ThumbBackend());
    // The test binding answers every HTTP request with 400, so the image
    // fails to load; the avatar keeps its icon and nothing is thrown.
    await tester.pumpAndSettle();
    final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar).first);
    expect(avatar.foregroundImage, isA<NetworkImage>());
    expect(avatar.onForegroundImageError, isNotNull);
    expect(
      find.descendant(
        of: find.byType(CircleAvatar).first,
        matching: find.byIcon(Icons.person),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a preview song plays its shelf as the queue', (tester) async {
    final played = await pumpArtist(tester, FlakyBackend());
    await tester.tap(find.text('Fake song 2'));
    expect(played.single.index, 1);
    expect(
      [for (final t in played.single.queue) t.videoId],
      ['fake-1', 'fake-2', 'fake-3'],
    );
  });

  testWidgets('Show all loads the whole shelf lazily and plays it', (
    tester,
  ) async {
    final b = FlakyBackend();
    final played = await pumpArtist(tester, b);
    expect(searchesOf(b, 'artistSection'), isEmpty);
    await tester.tap(showAll('songs'));
    await tester.pumpAndSettle();
    expect(searchesOf(b, 'artistSection'), [
      'artistSection:${FakeBackend.artistId}/songs',
    ]);
    expect(find.byType(ArtistSectionScreen), findsOneWidget);
    expect(find.byType(TrackTile), findsNWidgets(5));
    await tester.tap(find.text('Fake song 5'));
    expect((played.single.index, played.single.queue.length), (4, 5));
  });

  testWidgets('collabs: Show all lists multi-artist tracks', (tester) async {
    await pumpArtist(tester, FlakyBackend());
    await tester.tap(showAll('collabs'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Fake Artist, Guest'), findsOneWidget);
  });

  testWidgets('an album opens the collection screen', (tester) async {
    final b = FlakyBackend();
    await pumpArtist(tester, b);
    await tester.tap(find.text('Fake album'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionScreen), findsOneWidget);
    expect(b.calls, contains('browse:MPRE-fake/album'));
  });

  testWidgets('a related artist opens another artist screen', (tester) async {
    final b = FlakyBackend();
    await pumpArtist(tester, b);
    await tester.tap(find.text('Other Artist'));
    await tester.pumpAndSettle();
    expect(find.byType(ArtistScreen, skipOffstage: false), findsNWidgets(2));
    expect(b.calls.last, 'artist:UC-fake-other');
  });

  testWidgets('unknown artist shows the error view', (tester) async {
    final b = FlakyBackend()..failures['artist'] = networkDown;
    await pumpArtist(tester, b);
    expect(find.bySemanticsLabel('No connection'), findsOneWidget);
  });

  testWidgets('empty shelf list says so', (tester) async {
    final b = FlakyBackend();
    await pumpArtist(tester, b);
    b.empty = true;
    await tester.tap(showAll('videos'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Nothing here yet'), findsOneWidget);
  });
}

List<String> searchesOf(FlakyBackend b, String method) =>
    b.calls.where((c) => c.startsWith('$method:')).toList();

void _channelFallbackTests() {
  // UCjdOnSjVvi7OA-rrMWOXRFA (2026-11-12): a plain YouTube channel has no
  // YouTube Music artist page; its channel page is shown instead.
  testWidgets('a channel with no artist page opens as a channel', (
    tester,
  ) async {
    const id = FakeBackend.channelId;
    final b = FlakyBackend()
      ..failures['artist:$id'] = const BackendException(
        ErrorCode.notFound,
        'no artist $id',
      );
    await pumpArtist(tester, b, artistId: id);
    await tester.pumpAndSettle();
    expect(find.byType(ChannelScreen), findsOneWidget);
    expect(find.byType(BackendErrorView), findsNothing);
    expect(b.calls, contains('channel:$id/videos/0'));
  });
}
