import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

void main() {
  final tracks = [
    for (var i = 0; i < 40; i++)
      Track(videoId: 'v$i', title: 'T$i', artists: const []),
  ];

  Future<List<String>> pumpList(WidgetTester tester) async {
    final shown = <String>[];
    await pumpApp(
      tester,
      TrackShownScope(
        onShown: (t) => shown.add(t.videoId),
        child: TrackListView(
          backend: FlakyBackend(),
          tracks: tracks,
          onPlayTracks: (_, _) {},
        ),
      ),
    );
    await tester.pump();
    return shown;
  }

  testWidgets('visible rows are reported top first, once', (tester) async {
    final shown = await pumpList(tester);
    expect(shown.first, 'v0');
    expect(shown, isNot(contains('v39')));
    expect(shown, orderedEquals(shown.toSet().toList()));
    // 600 px of 56 px rows: the cache extent builds more rows than show.
    expect(shown.length, lessThan(16));
  });

  testWidgets('rows scrolled into view are reported when the scroll ends', (
    tester,
  ) async {
    final shown = await pumpList(tester);
    final before = shown.length;
    final gesture = await tester.startGesture(const Offset(200, 300));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -1500));
    await tester.pump();
    expect(shown.length, before); // nothing is requested mid-scroll
    await gesture.up();
    await tester.pumpAndSettle();
    expect(shown.length, greaterThan(before));
    expect(shown, isNot(contains('v39')));
  });

  testWidgets('horizontal shelves report the cards in view', (tester) async {
    final shown = <String>[];
    await pumpApp(
      tester,
      TrackShownScope(
        onShown: (t) => shown.add(t.videoId),
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final t in tracks.take(12))
              ShownTrack(
                track: t,
                child: const SizedBox(width: 300, height: 100),
              ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(shown.take(2), ['v0', 'v1']);
    expect(shown.length, lessThan(6)); // 800 px wide: three cards and change
  });

  testWidgets('swapping the callback keeps rows as they are', (tester) async {
    final first = <String>[];
    final second = <String>[];
    Future<void> pump(List<String> into) => pumpApp(
      tester,
      TrackShownScope(
        onShown: (t) => into.add(t.videoId),
        child: TrackListView(
          backend: FlakyBackend(),
          tracks: tracks.take(3).toList(),
          onPlayTracks: (_, _) {},
        ),
      ),
    );
    await pump(first);
    await pump(second);
    expect(first, ['v0', 'v1', 'v2']);
    expect(second, isEmpty); // rows already reported are not asked again
  });

  testWidgets('without a scope a row is just a row', (tester) async {
    await pumpApp(
      tester,
      TrackListView(
        backend: FlakyBackend(),
        tracks: tracks,
        onPlayTracks: (_, _) {},
      ),
    );
    await tester.pump();
    expect(find.text('T0'), findsOneWidget);
  });
}
