import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/host/core_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(CoreChannel.name);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  void answer(String? Function(MethodCall call) reply) {
    messenger.setMockMethodCallHandler(channel, (call) async => reply(call));
  }

  test(
    'forwards method and JSON params through the single call method',
    () async {
      late MethodCall seen;
      answer((call) {
        seen = call;
        return '{"version": "2026.10.10"}';
      });
      final result = await const CoreChannel().call('extract_audio', {
        'video_id': 'abc',
      });
      expect(seen.method, 'call');
      final args = seen.arguments as Map<Object?, Object?>;
      expect(args['method'], 'extract_audio');
      expect(jsonDecode(args['params']! as String), {'video_id': 'abc'});
      expect(result, {'version': '2026.10.10'});
    },
  );

  test('a null reply decodes as an empty object', () async {
    answer((_) => null);
    expect(await const CoreChannel().call('ytdlp_version'), isEmpty);
  });

  test('an error envelope throws CoreError', () async {
    answer((_) => '{"error": {"code": "network", "message": "offline"}}');
    await expectLater(
      const CoreChannel().call('ytdlp_update'),
      throwsA(
        isA<CoreError>()
            .having((e) => e.code, 'code', 'network')
            .having((e) => e.toString(), 'text', 'CoreError(network): offline'),
      ),
    );
  });

  test('an error envelope without a message still throws', () async {
    answer((_) => '{"error": {"code": "internal"}}');
    await expectLater(
      const CoreChannel().call('ytdlp_update'),
      throwsA(isA<CoreError>().having((e) => e.message, 'message', '')),
    );
  });
}
