import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/diagnostics/diagnostics_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(DiagnosticsChannel.name);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('each call maps to its Kotlin method', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'info' => {'files_dir': '/data/files'},
        'snapshot' => {
          'active_network': {'validated': true},
        },
        'logcat' => ['a', 'b'],
        'credentialLoad' => '{"password":"x"}',
        _ => null,
      };
    });
    const c = DiagnosticsChannel();
    expect(await c.info(), {'files_dir': '/data/files'});
    expect((await c.snapshot())['active_network'], {'validated': true});
    expect(await c.logcat(2000), ['a', 'b']);
    expect(await c.loadCredential(), '{"password":"x"}');
    await c.saveCredential('{}');
    await c.saveCredential(null);
    expect(calls.map((c) => c.method), [
      'info',
      'snapshot',
      'logcat',
      'credentialLoad',
      'credentialSave',
      'credentialSave',
    ]);
    expect(calls[2].arguments, 2000);
    expect(calls[4].arguments, '{}');
    expect(calls[5].arguments, isNull);
  });

  test('null answers become empty maps / lists', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    const c = DiagnosticsChannel();
    expect(await c.info(), isEmpty);
    expect(await c.logcat(1), isEmpty);
  });
}
