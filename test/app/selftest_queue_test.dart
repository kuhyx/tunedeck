import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/selftest.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeBackend backend;
  late PlayerController player;
  late SelfTestChannel selfTest;

  Future<Map<String, Object?>> send(
    String method, [
    Map<String, Object?>? args,
  ]) async =>
      jsonDecode(await selfTest.handle(MethodCall(method, args)))
          as Map<String, Object?>;

  void init() {
    backend = FakeBackend();
    player = fakePlayer(backend);
    selfTest = SelfTestChannel(
      player,
      backend,
      navigatorKey: GlobalKey<NavigatorState>(),
    )..attach();
    addTearDown(() async {
      player.dispose();
      await player.handler.dispose();
    });
  }

  test('queue commands: radio, play next, enqueue, move, remove', () async {
    init();
    var state = await send('state');
    expect(state['queue'], isEmpty);
    expect((state['queue_pos'], state['radio']), (null, false));

    state = await send('start_radio', {'video_id': 'fake-2'});
    expect(state['queue'], ['fake-2', 'fake-1', 'fake-3', 'fake-4', 'fake-5']);
    expect((state['queue_pos'], state['radio']), (0, true));
    expect(state['radio_tag'], 'RDAMVMfake-2');
    expect(state['video_id'], 'fake-2');

    state = await send('play_next', {'video_id': 'zoo'});
    expect((state['queue']! as List)[1], 'zoo');
    state = await send('enqueue', {'video_id': 'last'});
    expect((state['queue']! as List).last, 'last');

    state = await send('move', {'from': 1, 'to': 3});
    expect((state['queue']! as List).take(5), [
      'fake-2',
      'fake-1',
      'fake-3',
      'zoo',
      'fake-4',
    ]);
    state = await send('remove', {'position': 2});
    expect((state['queue']! as List).take(4), [
      'fake-2',
      'fake-1',
      'zoo',
      'fake-4',
    ]);
    expect((state['queue_pos'], state['radio']), (0, true));

    await send('next');
    expect((await send('state'))['queue_pos'], 1);
  });

  test('a failing radio answers the error, queue untouched', () async {
    init();
    backend.radioError = const BackendException(ErrorCode.network, 'down');
    final state = await send('start_radio', {'video_id': 'fake-2'});
    expect(state['error'], contains('down'));
    expect(player.items, isEmpty);
  });
}
