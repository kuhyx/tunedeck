import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck/app/bootstrap.dart';
import 'package:tunedeck/app/selftest.dart';
import 'package:tunedeck/host/host.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

/// Answers `capabilities` from a FakeBackend-like table, or fails.
class _Transport implements Transport {
  _Transport(this.answer);

  final Json answer;

  @override
  Future<Json> call(String method, Json params) async => answer;
}

void main() {
  group('SelfTestChannel', () {
    late FakeBackend backend;
    late PlayerController player;
    late SelfTestChannel selfTest;
    final navigator = GlobalKey<NavigatorState>();

    Future<Map<String, Object?>> send(
      String method, [
      Map<String, Object?>? args,
    ]) async =>
        jsonDecode(await selfTest.handle(MethodCall(method, args)))
            as Map<String, Object?>;

    // Built inside the test body: streams made in setUp live outside the
    // widget tester's fake-async zone (SponsorBlock lookups never land).
    void init() {
      backend = FakeBackend();
      player = fakePlayer(backend);
      selfTest = SelfTestChannel(
        player,
        backend,
        navigatorKey: navigator,
        cookieReader: FakeCookieReader(),
        loginWebView: fakeLoginWebView,
      )..attach();
      addTearDown(() async {
        player.dispose();
        await player.handler.dispose();
      });
    }

    testWidgets('drives the real controller and reports state', (tester) async {
      init();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const SizedBox()),
      );
      var state = await send('play_youtube', {'video_id': 'fake-3'});
      // No channel_id (a YouTube Music row): the row title stays.
      expect((state['title'], state['video_id']), ('fake-3', 'fake-3'));
      expect(state.keys, containsAll(['playing', 'position_ms', 'processing']));
      expect(state['source'], contains('fake-3'));
      expect(state['segments'], isEmpty);
      expect(state['skips'], 0);
      backend.segments['fake-2'] = const [
        SponsorSegment(
          category: SponsorCategory.intro,
          action: SegmentAction.skip,
          start: Duration.zero,
          end: Duration(seconds: 7),
        ),
      ];
      await send('play_youtube', {'video_id': 'fake-2'});
      await tester.pump();
      state = await send('seek', {'position_ms': 1000});
      await tester.pump();
      state = await send('state');
      expect(state['segments'], hasLength(1));
      expect(state['skips'], greaterThanOrEqualTo(1));

      state = await send('play_youtube', {
        'video_ids': ['fake-1', 'fake-2'],
      });
      expect(player.items, hasLength(2));
      await send('next');
      expect(player.index, 1);
      expect(await send('shown', {'video_id': 'fake-4'}), contains('playing'));

      state = await send('play_episode', {'feed_url': 'https://fake/feed'});
      expect(player.current, isA<EpisodeItem>());

      await player.handler.play();
      await send('pause');
      expect(player.playing, isFalse);
      await send('pause'); // already paused: no-op
      expect((await send('state'))['playing'], isFalse);
      await send('play'); // PLAY resumes a paused queue
      expect(player.playing, isTrue);
      await send('play'); // already playing: no-op
      expect(player.playing, isTrue);
      await send('pause');

      await send('open_login');
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      await send('close_route');
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsNothing);

      // A whole Track (as a JSON string) keeps its artist links.
      state = await send('play_youtube', {
        'video_id': 'fake-4',
        'track_json': jsonEncode({
          'video_id': 'fake-4',
          'title': 'Linked',
          'artists': ['Fake Artist'],
          'artist_ids': [FakeBackend.artistId],
        }),
      });
      expect(state['title'], 'Linked');
      final linked = (player.current! as YoutubeItem).track;
      expect(linked.artistLinks.single.$2, FakeBackend.artistId);

      expect((await send('nope'))['error'], contains('unknown command'));
      expect((await send('play_youtube'))['error'], isNotNull);
    });
  });

  group('bootstrap', () {
    Host host(Json caps) => Host(
      transport: _Transport(caps),
      localUrlFor: (t) => Uri.file(t.path),
      cookieReader: FakeCookieReader(),
    );

    Future<TunedeckApp> boot(Json caps, {bool selfTest = false}) async {
      late PlayerController made;
      final app = await bootstrap(
        host(caps),
        selfTest: selfTest,
        startPlayer:
            (
              backend, {
              required localUrlFor,
              youtubeAvailable,
              localCopyFor,
              downloadAhead,
              sponsorPrefs,
              latency,
              store,
            }) async {
              expect(localUrlFor(localTrack), Uri.file('/music/a.m4a'));
              expect(sponsorPrefs!().autoDownload, isTrue);
              expect(await localCopyFor!(const LocalItem(localTrack)), isNull);
              expect(downloadAhead != null, youtubeAvailable);
              return made = fakePlayer(
                backend,
                youtube: youtubeAvailable ?? true,
              );
            },
      ) as TunedeckApp;
      addTearDown(() async {
        app.downloads.dispose();
        made.dispose();
        await made.handler.dispose();
      });
      return app;
    }

    testWidgets('YouTube host keeps the cookie reader', (tester) async {
      final app = await boot({
        'youtube_available': true,
        'ytdlp_version': '1',
      }, selfTest: true);
      expect(app.youtubeAvailable, isTrue);
      expect(app.cookieReader, isNotNull);
      expect(app.navigatorKey, isNotNull);
    });

    testWidgets('no YouTube (or a failing core) hides login', (tester) async {
      var app = await boot({'youtube_available': false});
      expect(app.youtubeAvailable, isFalse);
      expect(app.cookieReader, isNull);
      app = await boot({
        'error': {'code': 'internal', 'message': 'core not configured'},
      });
      expect(app.youtubeAvailable, isFalse);
    });
  });
}
