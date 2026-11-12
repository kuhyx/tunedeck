import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'fake_engine.dart';

/// A real PlayerController + handler over a [FakeEngine].
PlayerController fakePlayer(Backend backend, {bool youtube = true}) =>
    PlayerController(
      TunedeckAudioHandler(
        backend,
        FakeEngine(),
        localUrlFor: (t) => Uri.file(t.path),
      ),
      backend,
      youtubeAvailable: youtube,
    );

/// Cookie jar that always holds a logged-in YouTube cookie.
class FakeCookieReader implements CookieReader {
  @override
  Future<String?> cookiesFor(String url) async => 'SAPISID=x; SID=y';
}

/// Login "WebView": one button that lands on music.youtube.com.
Widget fakeLoginWebView(
  BuildContext context,
  Uri initial,
  ValueChanged<Uri> onUrl,
) => TextButton(
  onPressed: () => onUrl(Uri.parse('https://music.youtube.com/')),
  child: Text('fake google ${initial.host}'),
);

/// A tiny local track.
const LocalTrack localTrack = LocalTrack(
  path: '/music/a.m4a',
  title: 'Local A',
  source: TrackSource.local,
);
