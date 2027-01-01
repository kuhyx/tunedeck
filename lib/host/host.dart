import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// What one platform contributes: how to reach the core, how to open a
/// local file, and (Android only) how to read the login WebView's cookies.
class Host {
  /// Bundles the platform edges.
  const new({
    required this.transport,
    required this.localUrlFor,
    this.cookieReader,
    this.signIn,
    this.latency,
    this.diagnostics,
  });

  /// MethodChannel on Android, HTTP to the desktop wrapper on web.
  final Transport transport;

  /// Playable URI of a downloaded / local file.
  final LocalUrlFor localUrlFor;

  /// Android: reads the login WebView's cookies.
  final CookieReader? cookieReader;

  /// Web: login in a browser window the desktop wrapper opens.
  final WindowSignIn? signIn;

  /// Where tap-to-audible records go (Android: logcat + a capped file).
  final LatencySink? latency;

  /// Opens this platform's diagnostics (Android: log file, probes, upload);
  /// null means the in-memory kind.
  final Future<Diagnostics> Function()? diagnostics;
}
