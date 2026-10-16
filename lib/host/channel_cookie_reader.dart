import 'package:flutter/services.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

/// [CookieReader] backed by `android.webkit.CookieManager` (MainActivity.kt).
///
/// The login WebView's httpOnly cookies (SAPISID, __Secure-3PAPISID) are not
/// visible to `document.cookie`, so they are read natively, already in
/// `Cookie:` header form.
class ChannelCookieReader implements CookieReader {
  /// Creates the reader; [channel] is injectable for tests.
  const new({this.channel = const MethodChannel(name)});

  /// The platform channel name shared with `MainActivity.kt`.
  static const String name = 'tunedeck/cookies';

  /// The underlying platform channel.
  final MethodChannel channel;

  @override
  Future<String?> cookiesFor(String url) async {
    final cookies = await channel.invokeMethod<String>('cookiesFor', url);
    return (cookies == null || cookies.isEmpty) ? null : cookies;
  }
}
