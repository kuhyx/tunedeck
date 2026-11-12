import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

class _Fake extends NoopDiagnostics {
  _Fake({this.fail = false});
  final bool fail;
  final List<(Object?, String)> built = [];

  @override
  Future<String> buildReport({
    Object? error,
    StackTrace? stack,
    String where = 'app',
  }) async {
    if (fail) throw StateError('probe exploded');
    built.add((error, where));
    return 'R' * 2048;
  }
}

void main() {
  late List<String> clipboard;

  setUp(() {
    clipboard = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  });

  Future<void> pump(WidgetTester tester, Widget button) => tester.pumpWidget(
    MaterialApp(
      theme: buildDarkTheme(),
      home: Scaffold(body: Center(child: button)),
    ),
  );

  testWidgets('with an error: "Copy for Claude" copies its report', (
    tester,
  ) async {
    final d = _Fake();
    final error = StateError('boom');
    await pump(
      tester,
      CopyDiagnosticsButton(error: error, where: 'settings', diagnostics: d),
    );
    await tester.tap(find.text('Copy for Claude'));
    await tester.pumpAndSettle();
    expect(d.built.single, (error, 'settings'));
    expect(clipboard.single, 'R' * 2048);
    expect(find.text('Copied 2 KB for Claude'), findsOneWidget);
  });

  testWidgets('without an error: "Copy diagnostics", from the instance', (
    tester,
  ) async {
    final before = Diagnostics.instance;
    addTearDown(() => Diagnostics.instance = before);
    final d = _Fake();
    Diagnostics.instance = d;
    await pump(tester, const CopyDiagnosticsButton());
    await tester.tap(find.text('Copy diagnostics'));
    await tester.pumpAndSettle();
    expect(d.built.single.$1, isNull);
    expect(clipboard, hasLength(1));
  });

  testWidgets('a failing report shows an error, copies nothing', (
    tester,
  ) async {
    await pump(tester, CopyDiagnosticsButton(diagnostics: _Fake(fail: true)));
    await tester.tap(find.text('Copy diagnostics'));
    await tester.pumpAndSettle();
    expect(clipboard, isEmpty);
    expect(find.textContaining('probe exploded'), findsOneWidget);
  });
}
