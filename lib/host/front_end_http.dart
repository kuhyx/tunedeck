/// Cover images inside tunedeck, even where the home DNS sinkholes them.
library;

import 'dart:io';

/// Image hosts (and their subdomains) re-routed when DNS refuses them; the
/// Dart half of `core/tunedeck_core/gfe_dns.py`, which explains the trick.
const coverDomains = ['ytimg.com', 'ggpht.com', 'yt3.googleusercontent.com'];

/// Names that resolve to a Google front end today, tried in order.
const googleFrontEnds = [
  'music.youtube.com',
  'www.google.com',
  'www.googleapis.com',
];

/// Signature of [InternetAddress.lookup], injectable for tests.
typedef Lookup = Future<List<InternetAddress>> Function(String host);

/// Gives every [HttpClient] of the app (cover images, the notification's
/// artwork) the front-end fallback: a sinkholed cover host is reached at a
/// front-end address, with TLS still verifying the real hostname. All other
/// hosts, and cover hosts that resolve, connect as before.
class FrontEndHttpOverrides extends HttpOverrides {
  /// [lookup] and [frontEnds] are injectable for tests.
  new({this.lookup = InternetAddress.lookup, this.frontEnds = googleFrontEnds});

  /// Resolves a name.
  final Lookup lookup;

  /// Stand-in names, tried in order.
  final List<String> frontEnds;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (uri, proxyHost, proxyPort) =>
            proxyHost != null && proxyPort != null
            ? Socket.startConnect(proxyHost, proxyPort)
            : _connect(uri, context);

  /// The name to connect to for [host]: itself, or a front end when [host]
  /// is a sinkholed cover host.
  Future<String> routeFor(String host) async {
    if (!_isCoverHost(host) || await _resolves(host)) return host;
    for (final front in frontEnds) {
      if (await _resolves(front)) return front;
    }
    return host;
  }

  Future<ConnectionTask<Socket>> _connect(
    Uri uri,
    SecurityContext? context,
  ) async {
    final secure = uri.isScheme('https');
    final route = await routeFor(uri.host);
    if (secure && route == uri.host) {
      return await SecureSocket.startConnect(route, uri.port, context: context);
    }
    final task = await Socket.startConnect(route, uri.port);
    if (!secure) return task;
    return ConnectionTask.fromSocket(
      task.socket.then(
        (s) => SecureSocket.secure(s, host: uri.host, context: context),
      ),
      task.cancel,
    );
  }

  static bool _isCoverHost(String host) {
    final name = host.toLowerCase();
    return coverDomains.any((d) => name == d || name.endsWith('.$d'));
  }

  /// Whether [host] has an answer that is not a blocklist sink
  /// (0.0.0.0, ::, loopback).
  Future<bool> _resolves(String host) async {
    try {
      final found = await lookup(host);
      return found.any(
        (a) => !a.isLoopback && a.rawAddress.any((byte) => byte != 0),
      );
    } on SocketException {
      return false;
    }
  }
}
