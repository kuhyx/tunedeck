import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class _Controller extends PlatformWebViewController
    with MockPlatformInterfaceMixin {
  _Controller(super.params) : super.implementation();

  final List<String> log = [];
  Uri? loaded;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async =>
      log.add('js:${javaScriptMode.name}');

  @override
  Future<void> setUserAgent(String? userAgent) async =>
      log.add('ua:$userAgent');

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async => log.add('delegate');

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    log.add('load');
    loaded = params.uri;
  }
}

class _Delegate extends PlatformNavigationDelegate
    with MockPlatformInterfaceMixin {
  _Delegate(super.params) : super.implementation();

  UrlChangeCallback? onUrl;
  PageEventCallback? onFinished;

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async {}

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {}

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async =>
      onFinished = onPageFinished;

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {}

  @override
  Future<void> setOnWebResourceError(
    WebResourceErrorCallback onWebResourceError,
  ) async {}

  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async =>
      onUrl = onUrlChange;

  @override
  Future<void> setOnHttpAuthRequest(
    HttpAuthRequestCallback onHttpAuthRequest,
  ) async {}

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async {}

  @override
  Future<void> setOnSSlAuthError(SslAuthErrorCallback onSslAuthError) async {}
}

class _Widget extends PlatformWebViewWidget with MockPlatformInterfaceMixin {
  _Widget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const Text('native webview');
}

class _Platform extends WebViewPlatform with MockPlatformInterfaceMixin {
  late _Controller controller;
  late _Delegate delegate;

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => controller = _Controller(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => delegate = _Delegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _Widget(params);
}

void main() {
  testWidgets('configures the WebView and forwards navigation', (tester) async {
    final platform = _Platform();
    WebViewPlatform.instance = platform;
    final seen = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => googleWebView(context, loginStartUrl, seen.add),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('native webview'), findsOneWidget);
    expect(platform.controller.loaded, loginStartUrl);
    expect(platform.controller.log, [
      'js:unrestricted',
      'ua:$loginUserAgent',
      'delegate',
      'load',
    ]);
    expect(loginUserAgent, isNot(contains('; wv')));

    platform.delegate.onUrl!(
      const UrlChange(url: 'https://music.youtube.com/'),
    );
    platform.delegate.onFinished!('https://music.youtube.com/watch');
    platform.delegate.onUrl!(const UrlChange(url: null)); // no url: ignored
    platform.delegate.onFinished!('http://[bad'); // unparsable: ignored
    expect(seen.map((u) => u.toString()), [
      'https://music.youtube.com/',
      'https://music.youtube.com/watch',
    ]);
  });
}
