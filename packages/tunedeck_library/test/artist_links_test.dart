import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

const _duo = Track(
  videoId: 'fake-2',
  title: 'Duet',
  artists: ['Fake Artist', 'Guest', 'Nameless'],
  artistIds: [FakeBackend.artistId, 'UC-fake-other', null],
);

const _upload = Track(
  videoId: 'fake-3',
  title: 'Upload',
  artists: ['Fake Channel'],
  channelId: FakeBackend.channelId,
);

/// A button that runs [openTrackArtist] for [track].
Future<FlakyBackend> pumpOpener(WidgetTester tester, Track track) async {
  final b = FlakyBackend();
  await pumpApp(
    tester,
    Builder(
      builder: (context) => TextButton(
        onPressed: () => openTrackArtist(
          context,
          backend: b,
          track: track,
          onPlayTracks: (_, _) {},
        ),
        child: const Text('open'),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return b;
}

/// A track row whose action sheet is open.
Future<FlakyBackend> pumpMenu(WidgetTester tester, Track track) async {
  final b = FlakyBackend();
  await pumpApp(
    tester,
    TrackTile(backend: b, track: track, onPlay: () {}, onPlayTracks: (_, _) {}),
  );
  await tester.tap(find.bySemanticsLabel('More'));
  await tester.pumpAndSettle();
  return b;
}

void main() {
  testWidgets('one artist id opens that artist directly', (tester) async {
    final b = await pumpOpener(tester, FlakyBackend().tracks.first);
    expect(find.byType(ArtistScreen), findsOneWidget);
    expect(b.calls.last, 'artist:${FakeBackend.artistId}');
  });

  testWidgets('several artist ids ask which one (nameless skipped)', (
    tester,
  ) async {
    final b = await pumpOpener(tester, _duo);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Guest'), findsOneWidget);
    expect(find.text('Nameless'), findsNothing);
    await tester.tap(find.text('Guest'));
    await tester.pumpAndSettle();
    expect(b.calls.last, 'artist:UC-fake-other');
    expect(find.text('Other Artist'), findsWidgets);
  });

  testWidgets('a YouTube upload opens its channel', (tester) async {
    final b = await pumpOpener(tester, _upload);
    expect(find.byType(ChannelScreen), findsOneWidget);
    expect(b.calls.first, 'channel:${FakeBackend.channelId}/videos/0');
  });

  testWidgets('no ids at all: nothing opens', (tester) async {
    await pumpOpener(tester, const Track(videoId: 'x', title: 'x'));
    expect(find.byType(ArtistScreen), findsNothing);
    expect(find.byType(ChannelScreen), findsNothing);
  });

  testWidgets('menu: Go to artist and Go to channel', (tester) async {
    await pumpMenu(tester, FlakyBackend().tracks.first);
    expect(find.bySemanticsLabel('Go to channel'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Go to artist'));
    await tester.pumpAndSettle();
    expect(find.byType(ArtistScreen), findsOneWidget);
  });

  testWidgets('menu: Go to channel opens the channel', (tester) async {
    await pumpMenu(tester, _upload);
    expect(find.bySemanticsLabel('Go to artist'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Go to channel'));
    await tester.pumpAndSettle();
    expect(find.byType(ChannelScreen), findsOneWidget);
  });

  testWidgets('menu: several artists go through the picker', (tester) async {
    await pumpMenu(tester, _duo);
    expect(find.bySemanticsLabel('Go to channel'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Go to artist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fake Artist').last);
    await tester.pumpAndSettle();
    expect(find.byType(ArtistScreen), findsOneWidget);
  });

  testWidgets('menu without onPlayTracks offers no links', (tester) async {
    await pumpApp(
      tester,
      TrackTile(backend: FlakyBackend(), track: _upload, onPlay: () {}),
    );
    await tester.tap(find.bySemanticsLabel('More'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Go to channel'), findsNothing);
  });

  testWidgets('a live track row carries the LIVE badge', (tester) async {
    await pumpApp(
      tester,
      TrackTile(
        backend: FlakyBackend(),
        track: const Track(videoId: 'l', title: 'Stream', live: true),
        onPlay: () {},
      ),
    );
    expect(find.text('LIVE'), findsOneWidget);
  });
}
