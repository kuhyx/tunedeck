import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck/app/bootstrap.dart';
import 'package:tunedeck/host/host.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

import '../support/rig.dart';

class _Transport implements Transport {
  @override
  Future<Json> call(String method, Json params) async => {
    'youtube_available': false,
  };
}

void main() {
  // The default start-up is the real audio_service + just_audio engine; the
  // plugins answer harmlessly in the VM, so the call is exercised end to end.
  // Except path_provider: AudioService.init builds flutter_cache_manager's
  // DefaultCacheManager, which asks for directories without awaiting. With no
  // handler that MissingPluginException can land after the test completed
  // (seen under the gate's parallel load), so the channel answers a temp dir.
  // Neither the handler nor the dir is torn down: the cache manager's work
  // outlives the test, and removing either would bring the race back.
  test('the default player start-up builds the real player', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('tunedeck_bootstrap_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
    final host = Host(
      transport: _Transport(),
      localUrlFor: (t) => Uri.file(t.path),
      cookieReader: FakeCookieReader(),
    );
    final app = await bootstrap(host, selfTest: false) as TunedeckApp;
    addTearDown(() async {
      app.downloads.dispose();
      app.player.dispose();
      await app.player.handler.dispose();
    });
    expect(app.youtubeAvailable, isFalse);
  });
}
