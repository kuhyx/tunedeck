/// Seam for reading the WebView's cookie jar.
library;

/// Reads the cookies the login WebView stored for a URL.
///
/// webview_flutter exposes no cookie reader and `document.cookie` hides
/// httpOnly cookies (SAPISID, __Secure-3PAPISID are httpOnly), so the host
/// app implements this natively. On Android that is
/// `android.webkit.CookieManager.getInstance().getCookie(url)` behind a
/// MethodChannel; the result is already in `Cookie:` header form.
abstract interface class CookieReader {
  /// Cookie header value (`a=1; b=2`) for [url], or null if there is none.
  Future<String?> cookiesFor(String url);
}
