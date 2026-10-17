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
  test('the default player start-up builds the real player', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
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
