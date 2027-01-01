import 'package:tunedeck/host/host.dart';
import 'package:tunedeck/host/http_transport.dart';
import 'package:tunedeck/host/web_token.dart';
import 'package:tunedeck/host/wrapper_sign_in.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:web/web.dart' as web;

/// The browser loads images itself; [createHost] routes the blocked ones.
void prepareNetwork() {}

/// Web (desktop wrapper): take the `#token=` fragment before the router can
/// read it as a route, keep it in sessionStorage (survives reload), strip it
/// from the address bar, then talk HTTP to the same origin.
Host createHost() {
  final fromUrl = tokenFromFragment(web.window.location.hash);
  if (fromUrl != null) {
    web.window.sessionStorage.setItem(tokenStorageKey, fromUrl);
    final loc = web.window.location;
    web.window.history.replaceState(null, '', '${loc.pathname}${loc.search}');
  }
  final token = web.window.sessionStorage.getItem(tokenStorageKey) ?? '';
  coverRoute = (url) => wrapperCover(url, token);
  final transport = HttpTransport(
    endpoint: Uri.base.resolve('/api/call'),
    token: token,
  );
  return Host(
    transport: transport,
    signIn: WrapperSignIn(transport),
    localUrlFor: (track) => mediaUrl(track.path, token),
  );
}
