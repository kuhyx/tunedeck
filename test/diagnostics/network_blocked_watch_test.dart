import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/diagnostics/diagnostics_channel.dart';
import 'package:tunedeck/diagnostics/network_blocked_watch.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(DiagnosticsChannel.name);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    channel.setMethodCallHandler(null);
    NetworkBlockedState.blocked = null;
  });

  // What Kotlin's NetworkCallback sends when the status changes.
  Future<void> push(Object? blocked) => messenger.handlePlatformMessage(
    DiagnosticsChannel.name,
    const StandardMethodCodec().encodeMethodCall(
      MethodCall('networkBlockedChanged', blocked),
    ),
    (_) {},
  );

  test('pulls the current value, then follows the pushes', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return true;
    });
    await watchNetworkBlocked();
    expect(calls, ['networkBlocked']);
    expect(NetworkBlockedState.blocked, isTrue);
    await push(false);
    expect(NetworkBlockedState.blocked, isFalse);
    await push(null);
    expect(NetworkBlockedState.blocked, isNull);
  });

  test('a push that lands before the pull answers wins', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      await push(true); // newer than the value this answer carries
      return false;
    });
    await watchNetworkBlocked();
    expect(NetworkBlockedState.blocked, isTrue);
  });

  test('a failing pull leaves the flag unknown', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'diagnostics');
    });
    await watchNetworkBlocked();
    expect(NetworkBlockedState.blocked, isNull);
  });

  test('other incoming methods are ignored', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    await watchNetworkBlocked();
    await messenger.handlePlatformMessage(
      DiagnosticsChannel.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('other')),
      (_) {},
    );
    expect(NetworkBlockedState.blocked, isNull);
  });
}
