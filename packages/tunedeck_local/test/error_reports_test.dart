import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/retry_on_resume.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

/// Counts every `reportError` and every built report.
class _Recorder extends NoopDiagnostics {
  final List<(Object, String)> reports = [];
  final List<(Object?, String)> built = [];

  @override
  void reportError(Object error, StackTrace? stack, {String where = 'app'}) =>
      reports.add((error, where));

  @override
  Future<String> buildReport({
    Object? error,
    StackTrace? stack,
    String where = 'app',
  }) async {
    built.add((error, where));
    return 'report';
  }
}

void main() {
  late _Recorder d;
  late List<String> clipboard;

  setUp(() {
    d = _Recorder();
    Diagnostics.instance = d;
    addTearDown(() => Diagnostics.instance = const NoopDiagnostics());
    clipboard = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  });

  testWidgets('SectionErrorTile: copy icon copies the report, one report', (
    tester,
  ) async {
    final error = StateError('boom');
    Widget tile() => Scaffold(
      body: SectionErrorTile(
        area: 'ytdlp_version',
        icon: Icons.terminal,
        error: error,
        onRetry: () {},
      ),
    );
    await pumpScreen(tester, tile());
    await pumpScreen(tester, tile());
    expect(d.reports.single, (error, 'settings: ytdlp_version'));
    expect(find.byIcon(Icons.terminal), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Copy for Claude'));
    await tester.pumpAndSettle();
    expect(d.built.single, (error, 'settings: ytdlp_version'));
    expect(clipboard.single, 'report');
  });

  testWidgets('SectionErrorTile: not_logged_in is not a break', (tester) async {
    await pumpScreen(
      tester,
      Scaffold(
        body: SectionErrorTile(
          area: 'login_status',
          icon: Icons.account_circle,
          error: const BackendException(ErrorCode.notLoggedIn, 'login'),
          onRetry: () {},
        ),
      ),
    );
    expect(d.reports, isEmpty);
  });

  testWidgets('AsyncBody failure: "Copy for Claude" and one report', (
    tester,
  ) async {
    final failed = Future<int>.error(netError);
    unawaited(failed.then((_) {}, onError: (_) {}));
    await pumpScreen(
      tester,
      Scaffold(
        body: AsyncBody<int>(
          future: failed,
          builder: (_, _) => const SizedBox(),
          onRetry: () {},
          where: 'podcasts',
        ),
      ),
    );
    expect(find.bySemanticsLabel('Copy for Claude'), findsOneWidget);
    expect(d.reports.single, (netError, 'podcasts'));
  });

  testWidgets('yt-dlp update failure: copy icon and one report', (
    tester,
  ) async {
    final b = _FailingUpdate();
    await pumpScreen(tester, Scaffold(body: YtdlpSection(backend: b)));
    await tester.tap(find.bySemanticsLabel('Update yt-dlp (master)'));
    await tester.pump();
    expect(find.textContaining('Update failed'), findsOneWidget);
    expect(find.bySemanticsLabel('Copy for Claude'), findsOneWidget);
    expect(d.reports.single.$2, 'settings: yt-dlp update');
  });
}

class _FailingUpdate extends FakeBackend {
  @override
  Future<String> ytdlpUpdate() async => throw StateError('zipapp corrupt');
}
