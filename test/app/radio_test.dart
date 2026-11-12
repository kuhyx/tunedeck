import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/radio.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

void main() {
  late FakeBackend backend;
  late PlayerController player;

  void init() {
    backend = FakeBackend();
    player = fakePlayer(backend);
    addTearDown(() async {
      player.dispose();
      await player.handler.dispose();
    });
  }

  Track seed() => backend.tracks[1];

  test(
    'radioExtender asks for more after the last item, in the radio',
    () async {
      init();
      final more = await radioExtender(backend, 'RDX')(YoutubeItem(seed()));
      expect(backend.radioCalls.single, ('fake-2', 'RDX'));
      expect(
        [for (final i in more) i.videoId],
        ['fake-1', 'fake-3', 'fake-4', 'fake-5'],
      );
      expect(more, everyElement(isA<YoutubeItem>()));
      // A downloaded copy still extends by its YouTube id.
      await radioExtender(backend, 'RDX')(
        const LocalItem(
          LocalTrack(
            path: '/m/a.m4a',
            title: 'A',
            source: TrackSource.youtube,
            videoId: 'fake-4',
          ),
        ),
      );
      expect(backend.radioCalls.last, ('fake-4', 'RDX'));
      // Nothing to extend from: no call at all.
      expect(
        await radioExtender(backend, 'RDX')(const LocalItem(localTrack)),
        isEmpty,
      );
      expect(backend.radioCalls, hasLength(2));
    },
  );

  test(
    'startRadio: seed first and playing, radio tagged and extending',
    () async {
      init();
      backend.radioPages['fake-2'] = RadioPage(
        playlistId: 'RDAMVMfake-2',
        tracks: [backend.tracks[2], backend.tracks[3]],
      );
      await startRadio(player, backend, seed());
      expect([for (final e in player.entries) e.item.videoId].first, 'fake-2');
      expect(player.current?.videoId, 'fake-2');
      expect(player.index, 0);
      expect(player.radioActive, isTrue);
      expect(player.radioTag, 'RDAMVMfake-2');
      // Three items, so the queue runs low at once: it extends from the last.
      await pumpEventQueue();
      expect(backend.radioCalls.last, ('fake-4', 'RDAMVMfake-2'));
      expect(player.items.length, greaterThan(3));
    },
  );

  testWidgets('startRadioWithFeedback: a failure is a snackbar, queue kept', (
    tester,
  ) async {
    init();
    await player.playItems([YoutubeItem(backend.tracks.first)]);
    backend.radioError = const BackendException(ErrorCode.notLoggedIn, 'no');
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await startRadioWithFeedback(ctx, player, backend, seed());
    await tester.pump();
    expect(find.text('Log in to YouTube Music first'), findsOneWidget);
    expect(player.current?.videoId, 'fake-1');
    expect(player.radioActive, isFalse);
    // Success shows nothing and starts the radio.
    backend.radioError = null;
    await startRadioWithFeedback(ctx, player, backend, seed());
    expect(player.radioActive, isTrue);
  });
}
