import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck/app/selftest.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

void main() {
  late FakeBackend backend;
  late PlayerController player;
  late SelfTestChannel selfTest;
  final navigatorKey = GlobalKey<NavigatorState>();

  Future<Map<String, Object?>> send(
    WidgetTester tester,
    String method, [
    Map<String, Object?>? args,
  ]) async {
    final reply = await selfTest.handle(MethodCall(method, args));
    await tester.pumpAndSettle();
    return jsonDecode(reply) as Map<String, Object?>;
  }

  Future<void> init(WidgetTester tester) async {
    backend = FakeBackend();
    player = fakePlayer(backend);
    selfTest = SelfTestChannel(player, backend, navigatorKey: navigatorKey)
      ..attach();
    addTearDown(() async {
      player.dispose();
      await player.handler.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigatorKey, home: const SizedBox()),
    );
  }

  testWidgets('open_artist / open_channel push the pages by id', (
    tester,
  ) async {
    await init(tester);
    await send(tester, 'open_artist', {'artist_id': FakeBackend.artistId});
    expect(find.byType(ArtistScreen), findsOneWidget);
    tester
        .widget<ArtistScreen>(find.byType(ArtistScreen))
        .onPlayTracks([const Track(videoId: 'a', title: 'a')], 0);
    await tester.pumpAndSettle();
    expect((await send(tester, 'state'))['video_id'], 'a');
    await send(tester, 'close_route');
    await send(tester, 'open_channel', {'channel_id': FakeBackend.channelId});
    expect(find.byType(ChannelScreen), findsOneWidget);
  });

  testWidgets('state lists the player errors shown since attach', (
    tester,
  ) async {
    await init(tester);
    expect((await send(tester, 'state'))['errors'], isEmpty);
    player.handler.errors.first.ignore();
    await send(tester, 'play_youtube', {'video_id': 'no-such-video'});
    final errors = (await send(tester, 'state'))['errors']! as List<Object?>;
    expect(errors, isNotEmpty);
    expect(errors.first, contains('no-such-video'));
  });
}
