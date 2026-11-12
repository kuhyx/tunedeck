import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/harness.dart';
import 'support/scripted_backend.dart';

void main() {
  late Rig rig;

  Future<List<Track>> open(
    WidgetTester tester,
    List<QueueItem> items, {
    bool linked = true,
  }) async {
    rig = Rig();
    addTearDown(rig.dispose);
    final opened = <Track>[];
    await tester.pumpWidget(
      app(
        NowPlayingScreen(
          controller: rig.controller,
          onOpenArtist: linked ? (_, t) => opened.add(t) : null,
        ),
      ),
    );
    await rig.controller.playItems(items);
    await tester.pump();
    await tester.pump();
    return opened;
  }

  testWidgets('the artist line opens the playing track artist', (tester) async {
    final opened = await open(tester, [
      YoutubeItem(ScriptedBackend().tracks[1]),
    ]);
    await tester.tap(find.bySemanticsLabel('Go to artist Fake Artist'));
    expect(opened.single.videoId, 'fake-2');
  });

  testWidgets('a channel-only upload links too', (tester) async {
    final opened = await open(tester, [
      const YoutubeItem(
        Track(
          videoId: 'fake-3',
          title: 'Upload',
          artists: ['Uploader'],
          artistIds: [null],
          channelId: 'UCx',
        ),
      ),
    ]);
    await tester.tap(find.byKey(const ValueKey('now-playing-artist')));
    expect(opened.single.channelId, 'UCx');
  });

  testWidgets('no link without ids, for episodes, or without a callback', (
    tester,
  ) async {
    await open(tester, [
      const YoutubeItem(Track(videoId: 'fake-3', title: 'x', artists: ['A'])),
    ]);
    expect(find.byKey(const ValueKey('now-playing-artist')), findsNothing);
    expect(find.text('A'), findsWidgets);
    await open(tester, [
      YoutubeItem(ScriptedBackend().tracks[0]),
    ], linked: false);
    expect(find.byKey(const ValueKey('now-playing-artist')), findsNothing);
  });

  testWidgets('a live item: live dot instead of a length, no seeking', (
    tester,
  ) async {
    await open(tester, [
      const YoutubeItem(Track(videoId: 'fake-1', title: 'Stream', live: true)),
    ]);
    expect(find.byKey(const ValueKey('seek-live')), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
  });

  test('QueueItem.live is only true for live YouTube tracks', () {
    const live = YoutubeItem(Track(videoId: 'a', title: 'a', live: true));
    expect(live.live, isTrue);
    expect(const YoutubeItem(Track(videoId: 'a', title: 'a')).live, isFalse);
    const local = LocalItem(
      LocalTrack(path: '/a', title: 'a', source: TrackSource.local),
    );
    expect(local.live, isFalse);
  });
}
