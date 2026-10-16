import 'dart:convert';

import 'package:flutter/material.dart';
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

    setUp(() {
      backend = FakeBackend();
      player = fakePlayer(backend);
      selfTest = SelfTestChannel(
        player,
        backend,
        navigatorKey: navigator,
        cookieReader: FakeCookieReader(),
        loginWebView: fakeLoginWebView,
      )..attach();
    });
    tearDown(() async {
      player.dispose();
      await player.handler.dispose();
    });

    testWidgets('drives the real controller and reports state', (tester) async {
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const SizedBox()),
      );
      var state = await send('play_youtube', {'video_id': 'fake-3'});
      expect(state['title'], 'fake-3');
      expect(state.keys, containsAll(['playing', 'position_ms', 'processing']));

      state = await send('play_episode', {'feed_url': 'https://fake/feed'});
      expect(player.current, isA<EpisodeItem>());

      await player.handler.play();
      await send('pause');
      expect(player.playing, isFalse);
      await send('pause'); // already paused: no-op
      expect((await send('state'))['playing'], isFalse);

      await send('open_login');
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      await send('close_route');
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsNothing);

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
        startPlayer: (backend, {required localUrlFor, youtubeAvailable}) async {
          expect(localUrlFor(localTrack), Uri.file('/music/a.m4a'));
          return made = fakePlayer(backend, youtube: youtubeAvailable ?? true);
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
