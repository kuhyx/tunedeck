/// The desktop wrapper's launch token: it opens `/#token=<tok>`, and the app
/// must read it before the router sees the fragment (pure, so VM-testable).
library;

import 'package:tunedeck/host/cover_domains.dart';

/// sessionStorage key the token survives reloads under.
const String tokenStorageKey = 'tunedeck.token';

/// The `token` value in a URL fragment (with or without the leading `#`),
/// e.g. `#token=abc` or `#/route?x=1&token=abc`; null when absent or empty.
String? tokenFromFragment(String fragment) {
  final raw = fragment.startsWith('#') ? fragment.substring(1) : fragment;
  final query = raw.contains('?') ? raw.substring(raw.indexOf('?') + 1) : raw;
  for (final pair in query.split('&')) {
    final eq = pair.indexOf('=');
    if (eq > 0 && pair.substring(0, eq) == 'token') {
      final value = Uri.decodeQueryComponent(pair.substring(eq + 1));
      if (value.isNotEmpty) return value;
    }
  }
  return null;
}

/// URL of a local file served by the wrapper (`/media?path=&token=`).
Uri mediaUrl(String path, String token) =>
    Uri(path: '/media', queryParameters: {'path': path, 'token': token});

/// Where the page loads the cover at [url] from: through the wrapper
/// (`/cover?url=&token=`) for YouTube's image hosts, which the PC blocks for
/// the page; any other address is loaded directly.
String wrapperCover(String url, String token) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return coverDomains.any((d) => host == d || host.endsWith('.$d'))
      ? '${Uri(path: '/cover', queryParameters: {'url': url, 'token': token})}'
      : url;
}
