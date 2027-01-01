import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

class _Window implements WindowSignIn {
  var opened = 0;
  var polled = 0;
  var loggedIn = false;
  BackendException? error;

  @override
  Future<void> open() async {
    opened++;
    if (error case final e?) throw e;
  }

  @override
  Future<AuthStatus> poll() async {
    polled++;
    return AuthStatus(loggedIn: loggedIn);
  }
}

void main() {
  Future<Future<bool?>> push(WidgetTester tester, _Window window) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: key, home: const SizedBox()),
    );
    final result = key.currentState!.push<bool>(
      MaterialPageRoute(builder: (_) => WindowLoginScreen(signIn: window)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return result;
  }

  testWidgets('waits for the sign-in window, then closes itself', (
    tester,
  ) async {
    final window = _Window();
    final result = await push(tester, window);
    expect(window.opened, 1);
    expect(find.byType(WindowLoginScreen), findsOneWidget);
    window.loggedIn = true;
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(find.byType(WindowLoginScreen), findsNothing);
  });

  testWidgets('going back stops the polling', (tester) async {
    final window = _Window();
    final result = await push(tester, window);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    final polled = window.polled;
    await tester.pump(const Duration(seconds: 10));
    expect(window.polled, polled);
    expect(await result, isNull);
  });

  testWidgets('an error is shown; retry opens the window again', (
    tester,
  ) async {
    final window = _Window()
      ..error = const BackendException(ErrorCode.internal, 'no browser');
    final result = await push(tester, window);
    expect(find.bySemanticsLabel(RegExp('Login failed')), findsOneWidget);
    window
      ..error = null
      ..loggedIn = true;
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(window.opened, 2);
    expect(await result, isTrue);
  });
}
