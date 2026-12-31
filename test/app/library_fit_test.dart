import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import '../support/fit_rig.dart';

/// Counts playlist loads, so a pull-to-refresh is visible.
class _CountingBackend extends FakeBackend {
  int loads = 0;

  @override
  Future<List<Playlist>> libraryPlaylists() {
    loads++;
    return super.libraryPlaylists();
  }
}

void main() {
  final playlist = RegExp(r'^P \d+$');
  late FakeBackend backend;
  Finder tile(String title) => find.ancestor(
    of: title == 'Liked songs'
        ? find.bySemanticsLabel(title)
        : find.text(title),
    matching: find.byType(LibraryTile),
  );

  /// The fake's own playlist plus `P 1`..`P 24`, so tap-through still works.
  Future<FitRig> pumpLibrary(WidgetTester tester) async {
    backend = _CountingBackend();
    for (var i = 1; i <= 24; i++) {
      await backend.createPlaylist('P $i');
    }
    return FitRig.pump(tester, backend, 'Library');
  }

  testWidgets('library fits one screen: no vertical scroll, 9+ tiles clear '
      'of the mini player and nav bar', (tester) async {
    final rig = await pumpLibrary(tester);
    final vertical = rig.verticalScrollables(find.byType(LibraryScreen));
    expect(vertical, isNotEmpty, reason: 'pull to refresh needs one');
    for (final s in vertical) {
      expect(s.position.maxScrollExtent, 0);
    }
    final tiles = rig.clearTiles(LibraryTile, RegExp('.'));
    expect(tiles.length, greaterThanOrEqualTo(9));
    expect(tiles.length, find.byType(LibraryTile).evaluate().length);
    expect(rig.clearTiles(LibraryTile, RegExp('^Liked songs\$')), hasLength(1));
    await rig.expectNoVerticalScroll(tiles);
  });

  testWidgets('swiping left shows the next page of playlists, and back', (
    tester,
  ) async {
    final rig = await pumpLibrary(tester);
    bool shown(String t) =>
        rig.clearTiles(LibraryTile, RegExp('^$t\$')).isNotEmpty;
    // Page 1 holds Liked songs, Fake playlist and P 1..P n.
    final next = 'P ${rig.clearTiles(LibraryTile, playlist).length + 1}';
    expect(rig.clearTiles(LibraryTile, playlist), isNotEmpty);
    expect(shown(next), isFalse);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(shown(next), isTrue);
    expect(shown('P 1'), isFalse);
    await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(shown('P 1'), isTrue);
  });

  testWidgets('Liked songs and a playlist open their screens', (tester) async {
    await pumpLibrary(tester);
    await tester.tap(tile('Liked songs'));
    await tester.pumpAndSettle();
    expect(find.byType(LikedSongsScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(tile('Fake playlist'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistScreen), findsOneWidget);
    expect(find.text('Fake song 3'), findsOneWidget);
  });

  testWidgets('long-press shows the track count', (tester) async {
    await pumpLibrary(tester);
    final count = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('2'),
    );
    await tester.longPress(tile('Fake playlist'));
    await tester.pumpAndSettle();
    expect(count, findsOneWidget);
    expect(find.byIcon(Icons.queue_music), findsWidgets);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistScreen), findsOneWidget);
  });

  testWidgets('pull down reloads the playlists', (tester) async {
    await pumpLibrary(tester);
    final before = (backend as _CountingBackend).loads;
    await tester.fling(tile('Liked songs'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect((backend as _CountingBackend).loads, greaterThan(before));
  });
}
