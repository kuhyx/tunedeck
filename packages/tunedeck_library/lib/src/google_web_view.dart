/// The real login WebView (swapped for a fake in tests).
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Builds the WebView; must call [onUrl] on every navigation.
typedef LoginWebViewBuilder = Widget Function(
  BuildContext context,
  Uri initial,
  ValueChanged<Uri> onUrl,
);

/// A Chrome-like user agent: Google refuses sign-in in Android's `; wv`
/// WebView ("This browser or app may not be secure").
const String loginUserAgent =
    'Mozilla/5.0 (Linux; Android 16; Pixel 6a) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/141.0.0.0 Mobile Safari/537.36';

/// Default [LoginWebViewBuilder]: a JS-enabled `WebViewWidget`.
Widget googleWebView(
  BuildContext context,
  Uri initial,
  ValueChanged<Uri> onUrl,
) => GoogleWebView(initial: initial, onUrl: onUrl);

/// WebView that reports each URL it reaches.
class GoogleWebView extends StatefulWidget {
  /// Creates the view and loads [initial].
  const new({required this.initial, required this.onUrl, super.key});

  /// First page.
  final Uri initial;

  /// Called for URL changes and finished page loads.
  final ValueChanged<Uri> onUrl;

  @override
  State<GoogleWebView> createState() => _GoogleWebViewState();
}

class _GoogleWebViewState extends State<GoogleWebView> {
  final WebViewController _controller = WebViewController();

  void _report(String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri != null) {
      widget.onUrl(uri);
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_configure());
  }

  Future<void> _configure() async {
    await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _controller.setUserAgent(loginUserAgent);
    await _controller.setNavigationDelegate(
      NavigationDelegate(
        onUrlChange: (change) => _report(change.url),
        onPageFinished: _report,
      ),
    );
    await _controller.loadRequest(widget.initial);
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _controller);
}
