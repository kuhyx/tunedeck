/// Auth and capability half of `FakeBackend`, split out to respect the
/// 250-line cap.
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/music_models.dart';

/// Login state from a cookie header, plus a fixed yt-dlp version.
mixin FakeAuth implements Backend {
  /// Whether YouTube calls succeed.
  bool get youtubeAvailable;

  /// Whether library calls succeed.
  abstract bool loggedIn;

  static const String _ytdlp = '2026.10.10.211620';

  @override
  Future<Capabilities> capabilities() async => Capabilities(
    youtubeAvailable: youtubeAvailable,
    ytdlpVersion: youtubeAvailable ? _ytdlp : null,
  );

  @override
  Future<String?> ytdlpVersion() async => (await capabilities()).ytdlpVersion;

  @override
  Future<String> ytdlpUpdate() async {
    if (!youtubeAvailable) {
      throw const BackendException(ErrorCode.youtubeUnavailable, 'fake');
    }
    return _ytdlp;
  }

  @override
  Future<AuthStatus> authStatus() async =>
      AuthStatus(loggedIn: loggedIn, accountName: loggedIn ? 'Fake' : null);

  @override
  Future<AuthStatus> authSetCookies(String cookies) async {
    if (!youtubeAvailable) {
      throw const BackendException(ErrorCode.youtubeUnavailable, 'fake');
    }
    loggedIn = cookies.contains('SAPISID');
    return await authStatus();
  }

  @override
  Future<void> authLogout() async => loggedIn = false;
}
