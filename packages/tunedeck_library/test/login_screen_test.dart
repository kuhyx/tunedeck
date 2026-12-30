import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

class FakeCookies implements CookieReader {
  FakeCookies(this.value);

  String? value;
  final List<String> asked = [];
  Completer<void>? gate;

  @override
  Future<String?> cookiesFor(String url) async {
    asked.add(url);
    await gate?.future;
    return value;
  }
}

/// Captures the URL callback so tests can "navigate".
class Harness {
  Harness({String? cookies = 'SAPISID=x; SID=y', FlakyBackend? backend})
    : cookies = FakeCookies(cookies),
      backend = backend ?? FlakyBackend(loggedIn: false);

  final FakeCookies cookies;
  final FlakyBackend backend;
  late ValueChanged<Uri> navigate;
  Uri? initial;
  final List<AuthStatus> loggedIn = [];

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: LoginScreen(
          backend: backend,
          cookieReader: cookies,
          onLoggedIn: loggedIn.add,
          webViewBuilder: (context, initial, onUrl) {
            this.initial = initial;
            navigate = onUrl;
            return const Text('webview');
          },
        ),
      ),
    );
  }

  Future<void> go(WidgetTester tester, String url) async {
    navigate(Uri.parse(url));
    await tester.pump();
    await tester.pump();
  }
}

void main() {
  testWidgets('starts at the Google sign-in page', (tester) async {
    final h = Harness();
    await h.pump(tester);
    expect(
      h.initial.toString(),
      'https://accounts.google.com/ServiceLogin'
      '?continue=https://music.youtube.com',
    );
    expect(find.text('webview'), findsOneWidget);
    expect(h.cookies.asked, isEmpty);
  });

  testWidgets('ignores pages other than music.youtube.com', (tester) async {
    final h = Harness();
    await h.pump(tester);
    await h.go(tester, 'https://accounts.google.com/signin/v2/challenge');
    await h.go(tester, 'https://evil.example/music.youtube.com');
    expect(h.cookies.asked, isEmpty);
  });

  testWidgets('captures cookies at music.youtube.com and reports success', (
    tester,
  ) async {
    final h = Harness();
    await h.pump(tester);
    await h.go(tester, 'https://music.youtube.com/');
    expect(h.cookies.asked, ['https://music.youtube.com']);
    expect(h.backend.calls, contains('authSetCookies:SAPISID=x; SID=y'));
    expect(find.bySemanticsLabel('Logged in as Fake'), findsOneWidget);
    expect(h.loggedIn.single.loggedIn, isTrue);
    // Further navigation does not re-capture.
    await h.go(tester, 'https://music.youtube.com/library');
    expect(h.cookies.asked, hasLength(1));
  });

  testWidgets('Done pops the screen', (tester) async {
    final h = Harness();
    await h.pump(tester);
    await h.go(tester, 'https://music.youtube.com/');
    expect(find.byTooltip('Done'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Done'));
    await tester.pumpAndSettle();
    // The only route cannot pop, so it stays; the button must not throw.
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows progress while saving', (tester) async {
    final h = Harness();
    h.cookies.gate = Completer<void>();
    await h.pump(tester);
    h.navigate(Uri.parse('https://music.youtube.com/'));
    await tester.pump();
    expect(find.byType(AppProgress), findsOneWidget);
    h.cookies.gate!.complete();
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('Logged in as Fake'), findsOneWidget);
  });

  testWidgets('no cookies -> failure, Try again recovers', (tester) async {
    final h = Harness(cookies: null);
    await h.pump(tester);
    await h.go(tester, 'https://music.youtube.com/');
    expect(
      find.bySemanticsLabel(
        'Login failed: No cookies were found after signing in.',
      ),
      findsOneWidget,
    );
    h.cookies.value = 'SAPISID=z';
    expect(find.byTooltip('Retry'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('Logged in as Fake'), findsOneWidget);
  });

  testWidgets('empty cookie string counts as no cookies', (tester) async {
    final h = Harness(cookies: '');
    await h.pump(tester);
    await h.go(tester, 'https://music.youtube.com/');
    expect(
      find.bySemanticsLabel(RegExp('No cookies were found')),
      findsOneWidget,
    );
  });

  testWidgets('cookies the backend rejects -> failure, back to sign-in', (
    tester,
  ) async {
    final h = Harness(cookies: 'SID=only');
    await h.pump(tester);
    await h.go(tester, 'https://music.youtube.com/');
    expect(
      find.bySemanticsLabel(RegExp('did not accept the login')),
      findsOneWidget,
    );
    expect(h.loggedIn, isEmpty);
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back to sign-in'));
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp('Login failed')), findsNothing);
    // Landing on music.youtube.com again retries automatically.
    h.cookies.value = 'SAPISID=ok';
    await h.go(tester, 'https://music.youtube.com/');
    expect(find.bySemanticsLabel('Logged in as Fake'), findsOneWidget);
  });

  testWidgets('backend error is shown', (tester) async {
    final h = Harness(
      backend: FlakyBackend()..failures['authSetCookies'] = networkDown,
    );
    await h.pump(tester);
    await h.go(tester, 'https://music.youtube.com/');
    expect(find.bySemanticsLabel('Login failed: offline'), findsOneWidget);
  });

  testWidgets('youtube_unavailable replaces the screen body', (tester) async {
    final h = Harness(
      backend: FlakyBackend()..failures['authSetCookies'] = ytUnavailable,
    );
    await h.pump(tester);
    await h.go(tester, 'https://music.youtube.com/');
    expect(
      find.bySemanticsLabel('YouTube unavailable on this device'),
      findsOneWidget,
    );
    expect(find.text('webview'), findsNothing);
  });

  testWidgets('leaving mid-capture does not throw', (tester) async {
    final h = Harness();
    h.cookies.gate = Completer<void>();
    await h.pump(tester);
    h.navigate(Uri.parse('https://music.youtube.com/'));
    await tester.pumpWidget(const SizedBox());
    h.cookies.gate!.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Done pops when the login screen was pushed', (tester) async {
    final h = Harness();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => LoginScreen(
                  backend: h.backend,
                  cookieReader: h.cookies,
                  webViewBuilder: (_, _, onUrl) {
                    h.navigate = onUrl;
                    return const Text('webview');
                  },
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await h.go(tester, 'https://music.youtube.com/');
    await tester.tap(find.bySemanticsLabel('Done'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });
}
