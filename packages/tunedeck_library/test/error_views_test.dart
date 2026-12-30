import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/paging_footer.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

const _blocked = BackendException(
  ErrorCode.network,
  'Cannot reach music.youtube.com: [Errno 13] Permission denied',
);

/// What `(a, b).wait` throws when [error] fails one side.
Future<Object> _waitError(Object error) async {
  try {
    await (Future.value(1), Future<int>.error(error)).wait;
  } on Object catch (e) {
    return e;
  }
  throw StateError('wait did not fail');
}

/// Background then foreground, as Android reports it.
void _resume(WidgetTester tester) {
  tester.binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
    ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

void main() {
  group('errorText', () {
    test('blocked network gets the actionable text', () {
      expect(errorText(_blocked), networkBlockedText);
    });

    test('ParallelWaitError is unwrapped to its first error', () async {
      final e = await _waitError(notLoggedIn);
      expect(errorText(e), 'Log in to YouTube Music first');
      expect(errorText(await _waitError(_blocked)), networkBlockedText);
    });
  });

  group('BackendErrorView', () {
    testWidgets('blocked network: clear message, never the wrapper', (
      tester,
    ) async {
      final e = await _waitError(_blocked);
      await pumpApp(tester, BackendErrorView(error: e, onRetry: () {}));
      expect(find.bySemanticsLabel('No connection'), findsOneWidget);
      expect(find.bySemanticsLabel(networkBlockedText), findsOneWidget);
      expect(find.textContaining('ParallelWaitError'), findsNothing);
    });

    testWidgets('a wrapped not-logged-in still shows the login banner', (
      tester,
    ) async {
      final e = await _waitError(notLoggedIn);
      await pumpApp(tester, BackendErrorView(error: e, onRetry: () {}));
      expect(find.byType(LoggedOutBanner), findsOneWidget);
    });

    testWidgets('extraAction sits next to Retry', (tester) async {
      await pumpApp(
        tester,
        BackendErrorView(
          error: _blocked,
          onRetry: () {},
          extraAction: const Text('extra-action'),
        ),
      );
      expect(find.bySemanticsLabel('Retry'), findsOneWidget);
      expect(find.text('extra-action'), findsOneWidget);
    });

    testWidgets('returning to the foreground retries once', (tester) async {
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      var retries = 0;
      await pumpApp(
        tester,
        BackendErrorView(error: _blocked, onRetry: () => retries++),
      );
      expect(retries, 0);
      _resume(tester);
      expect(retries, 1);
      _resume(tester);
      expect(retries, 2);
    });
  });

  testWidgets('a screen that failed in the background reloads on resume', (
    tester,
  ) async {
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    final backend = FlakyBackend()..failures['home'] = _blocked;
    await pumpApp(
      tester,
      HomeScreen(backend: backend, onPlayTracks: (_, _) {}),
    );
    expect(find.bySemanticsLabel(networkBlockedText), findsOneWidget);
    backend.failures.clear();
    _resume(tester);
    await tester.pump();
    await tester.pump();
    expect(find.text('Quick picks'), findsOneWidget);
  });

  testWidgets('a failed page retries on resume, once per resume', (
    tester,
  ) async {
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    var loads = 0;
    await pumpApp(
      tester,
      pagingFooter(
        error: _blocked,
        hasNext: true,
        busy: false,
        plain: true,
        onLoad: () => loads++,
      )!,
    );
    expect(find.bySemanticsLabel(networkBlockedText), findsOneWidget);
    _resume(tester);
    expect(loads, 1);
    await tester.tap(find.bySemanticsLabel('Retry'));
    expect(loads, 2);
  });

  testWidgets('paging footer: load more, spinner, nothing', (tester) async {
    Widget? footer({bool hasNext = true, bool busy = false}) => pagingFooter(
      error: null,
      hasNext: hasNext,
      busy: busy,
      plain: false,
      onLoad: () {},
    );
    expect(footer(hasNext: false), isNull);
    await pumpApp(tester, footer()!);
    expect(find.bySemanticsLabel('Load more'), findsOneWidget);
    await pumpApp(tester, footer(busy: true)!);
    expect(find.byType(AppProgress), findsOneWidget);
  });
}
