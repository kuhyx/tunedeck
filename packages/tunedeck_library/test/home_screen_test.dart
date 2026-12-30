import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/home_tile.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

Future<void> pumpHome(
  WidgetTester tester,
  FlakyBackend backend, {
  PlayTracks? onPlay,
  VoidCallback? onLogin,
}) => pumpApp(
  tester,
  HomeScreen(
    backend: backend,
    onPlayTracks: onPlay ?? (_, _) {},
    onLogin: onLogin,
  ),
);

void main() {
  testWidgets('a mix tile opens its playlist', (tester) async {
    await pumpHome(tester, _WithMix());
    expect(find.text('Fake song 1'), findsOneWidget);
    await tester.tap(find.text('My Supermix'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionScreen), findsOneWidget);
  });

  testWidgets('renders sections and plays from the tapped row', (tester) async {
    List<Track>? queue;
    int? index;
    await pumpHome(
      tester,
      FlakyBackend(),
      onPlay: (q, i) {
        queue = q;
        index = i;
      },
    );
    expect(find.text('Quick picks'), findsOneWidget);
    expect(find.text('Fake song 1'), findsOneWidget);
    await tester.tap(find.text('Fake song 3'));
    expect(index, 2);
    expect(queue, hasLength(5));
  });

  testWidgets('a 4K window gets more covers, not wider ones', (tester) async {
    tester.view
      ..physicalSize = const Size(3840, 2160)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpHome(tester, FlakyBackend());
    final tile = tester.getSize(find.byType(HomeTile).first);
    expect(tile.width, inInclusiveRange(200, 280));
  });

  testWidgets('pull to refresh reloads', (tester) async {
    final backend = FlakyBackend();
    await pumpHome(tester, backend);
    await tester.fling(find.text('Fake song 1'), const Offset(0, 400), 1000);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(backend.calls.where((c) => c.startsWith('home')), hasLength(2));
  });

  testWidgets('empty home', (tester) async {
    await pumpHome(tester, FlakyBackend()..empty = true);
    expect(find.bySemanticsLabel('Nothing here yet'), findsOneWidget);
  });

  testWidgets('not logged in shows banner', (tester) async {
    var logins = 0;
    await pumpHome(
      tester,
      FlakyBackend(loggedIn: false),
      onLogin: () => logins++,
    );
    await tester.tap(find.bySemanticsLabel('Log in'));
    expect(logins, 1);
  });

  testWidgets('youtube unavailable', (tester) async {
    await pumpHome(tester, FlakyBackend(youtubeAvailable: false));
    expect(
      find.bySemanticsLabel('YouTube unavailable on this device'),
      findsOneWidget,
    );
  });

  testWidgets('a section chip swaps the grid', (tester) async {
    await pumpHome(tester, _TwoSections());
    expect(find.text('Cover song'), findsOneWidget);
    await tester.pump(); // the cover's failed load falls back to the icon
    expect(find.byIcon(Icons.music_note), findsOneWidget);
    await tester.tap(find.text('Mix B'));
    await tester.pumpAndSettle();
    expect(find.text('Cover song'), findsNothing);
    expect(find.text('Fake song 2'), findsOneWidget);
  });

  testWidgets('long-press opens the sheet with a heart', (tester) async {
    int? index;
    await pumpHome(tester, FlakyBackend(), onPlay: (_, i) => index = i);
    expect(find.byType(LikeButton), findsNothing);
    // The tile's ink overlay sits on top of its title: press the tile.
    await tester.longPress(
      find
          .ancestor(of: find.text('Fake song 2'), matching: find.byType(Stack))
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(LikeButton), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Play'));
    await tester.pumpAndSettle();
    expect(index, 1);
  });
}

/// Two sections; the first track has a cover URL that fails to load.
class _TwoSections extends FlakyBackend {
  @override
  Future<List<Section>> home() async => [
    Section(
      title: 'Mix A',
      items: const [
        Track(
          videoId: 'cover-1',
          title: 'Cover song',
          thumbnail: 'https://cover.invalid/1.jpg',
        ),
      ],
    ),
    Section(title: 'Mix B', items: [tracks[1]]),
  ];
}

/// A personal row: one song, then a mix (a playlist) to open.
class _WithMix extends FlakyBackend {
  @override
  Future<List<Section>> home() async => [
    Section(
      title: 'Mixed for you',
      items: [tracks[0]],
      collections: const [
        Collection(
          browseId: 'RDTMAK5uy_mix',
          kind: CollectionKind.playlist,
          title: 'My Supermix',
        ),
      ],
    ),
  ];
}
