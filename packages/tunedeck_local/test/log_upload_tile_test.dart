import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

class _Fake extends NoopDiagnostics {
  UploadConfig config = const UploadConfig();
  final List<(UploadConfig, String?)> saved = [];
  final StreamController<UploadStatus> status = .broadcast();
  UploadStatus? last;
  UploadStatus testResult = UploadStatus(
    time: DateTime(2026, 10, 24, 9, 5),
    ok: true,
    message: 'uploaded /tunedeck-logs/logs/x.log',
  );

  @override
  Future<UploadConfig> uploadConfig() async => config;

  @override
  Future<void> saveUploadConfig(UploadConfig c, {String? password}) async {
    saved.add((c, password));
    config = UploadConfig(
      url: c.url,
      user: c.user,
      hasPassword: password == null ? config.hasPassword : password.isNotEmpty,
    );
  }

  @override
  Future<UploadStatus> testUpload() async => testResult;

  @override
  UploadStatus? get lastUpload => last;

  @override
  Stream<UploadStatus> get uploadStatus => status.stream;
}

Finder _field(String label) => find.ancestor(
  of: find.bySemanticsLabel(label),
  matching: find.byType(TextField),
);

Future<void> _open(WidgetTester tester, _Fake d) async {
  await pumpScreen(tester, Scaffold(body: LogUploadTile(diagnostics: d)));
  await tester.tap(find.byIcon(Icons.cloud_upload_outlined));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the defaults and "off" without a password', (
    tester,
  ) async {
    await _open(tester, _Fake());
    expect(find.text(defaultUploadUrl), findsOneWidget);
    expect(find.text(defaultUploadUser), findsOneWidget);
    expect(find.byKey(const Key('upload-off')), findsOneWidget);
  });

  testWidgets('Save stores URL, user and the typed password', (tester) async {
    final d = _Fake();
    await _open(tester, d);
    await tester.enterText(_field('Server URL'), ' https://h.example ');
    await tester.enterText(_field('Password'), 'hunter2');
    await tester.tap(find.bySemanticsLabel('Save'));
    await tester.pumpAndSettle();
    final (config, password) = d.saved.single;
    expect(config.url, 'https://h.example');
    expect(config.user, defaultUploadUser);
    expect(password, 'hunter2');
    expect(find.text('hunter2'), findsNothing, reason: 'field is cleared');
    expect(find.byKey(const Key('upload-idle')), findsOneWidget);
  });

  testWidgets('an empty password field keeps the stored one', (tester) async {
    final d = _Fake()..config = const UploadConfig(hasPassword: true);
    await _open(tester, d);
    await tester.tap(find.bySemanticsLabel('Save'));
    await tester.pumpAndSettle();
    expect(d.saved.single.$2, isNull);
    await tester.tap(find.bySemanticsLabel('Forget password'));
    await tester.pumpAndSettle();
    expect(d.saved.last.$2, '');
    expect(find.byKey(const Key('upload-off')), findsOneWidget);
  });

  testWidgets('the eye shows the password as plain, non-password text', (
    tester,
  ) async {
    await _open(tester, _Fake());
    TextField password() => tester.widget<TextField>(_field('Password'));
    expect(password().obscureText, isTrue, reason: 'hidden by default');
    await tester.tap(find.bySemanticsLabel('Show password'));
    await tester.pump();
    // A password-mode IME (Gboard) drops injected `adb input text`, so the
    // shown field must not ask for one in any way.
    expect(password().obscureText, isFalse);
    expect(password().keyboardType, TextInputType.text);
    expect(password().enableSuggestions, isTrue);
    expect(password().autofillHints ?? const <String>[], isEmpty);
    await tester.enterText(_field('Password'), 'hunter2');
    await tester.pump();
    expect(find.text('hunter2'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Hide password'));
    await tester.pump();
    expect(password().obscureText, isTrue);
  });

  testWidgets('Test upload shows its outcome; live statuses update it', (
    tester,
  ) async {
    final d = _Fake()..config = const UploadConfig(hasPassword: true);
    await _open(tester, d);
    await tester.tap(find.bySemanticsLabel('Test upload'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('upload-ok')), findsOneWidget);
    expect(find.textContaining('09:05 · uploaded'), findsOneWidget);
    d.status.add(
      UploadStatus(
        time: DateTime(2026, 10, 24, 10),
        ok: false,
        message: 'HTTP 401',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('upload-failed')), findsOneWidget);
    expect(find.text('10:00 · HTTP 401'), findsOneWidget);
  });

  testWidgets('icon-only buttons carry one-word tooltips', (tester) async {
    final d = _Fake()..config = const UploadConfig(hasPassword: true);
    await _open(tester, d);
    for (final w in ['Show', 'Save', 'Test', 'Forget']) {
      expect(find.byTooltip(w), findsOneWidget, reason: w);
    }
    await tester.tap(find.byTooltip('Show'));
    await tester.pump();
    expect(find.byTooltip('Hide'), findsOneWidget);
  });
}
