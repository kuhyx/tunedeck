import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/ai_dub_notices.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck/app/shell.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

const _streamText =
    'Only an AI-dubbed audio track was available for "Fake song 1"';
const _downloadText =
    'Downloaded "Fake song 2": only an AI-dubbed audio track was available';

void main() {
  late FakeBackend backend;
  late PlayerController player;
  late DownloadsController downloads;

  void init() {
    backend = FakeBackend()..aiDubbed.addAll({'fake-1', 'fake-2'});
    player = fakePlayer(backend);
    downloads = DownloadsController(backend);
    addTearDown(() async {
      downloads.dispose();
      player.dispose();
      await player.handler.dispose();
    });
  }

  Widget notices() => MaterialApp(
    theme: buildDarkTheme(),
    builder: (context, child) =>
        AiDubNotices(player: player, downloads: downloads, child: child!),
    home: const Scaffold(body: Text('home')),
  );

  testWidgets('a dubbed stream toasts once per playback start', (tester) async {
    init();
    await tester.pumpWidget(notices());
    await player.playItems([YoutubeItem(backend.tracks[0])]);
    await tester.pump();
    expect(find.text(_streamText), findsOneWidget);
    ScaffoldMessenger.of(tester.element(find.text('home'))).clearSnackBars();
    await tester.pumpAndSettle();
    // Rebuilds do not re-announce.
    await tester.pumpWidget(notices());
    await tester.pump();
    expect(find.text(_streamText), findsNothing);
    // A new playback start of the same track does.
    await player.playItems([YoutubeItem(backend.tracks[0])]);
    await tester.pump();
    await tester.pump();
    expect(find.text(_streamText), findsOneWidget);
  });

  testWidgets('a dubbed download toasts when it finishes', (tester) async {
    init();
    await tester.pumpWidget(notices());
    await downloads.startTrack('fake-2', title: 'Fake song 2');
    await tester.pump();
    await tester.pump();
    expect(find.text(_downloadText), findsOneWidget);
  });

  testWidgets('the app root wires the notices and the Downloads badge', (
    tester,
  ) async {
    init();
    await downloads.startTrack('fake-2', title: 'Fake song 2');
    await tester.pumpWidget(
      TunedeckApp(
        backend: backend,
        player: player,
        downloads: downloads,
        youtubeAvailable: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AiDubNotices), findsOneWidget);
    await tester.tap(find.text('Downloads'));
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(AiDubBadge), findsOneWidget);
  });

  group('launch audit', () {
    // Lets snackbar and debounce timers run out before the tree is torn down.
    Future<void> flush(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10));
    }

    Future<FakeBackend> launch(
      WidgetTester tester,
      AuditResult result, {
      Future<void>? gate,
      BackendException? error,
    }) async {
      init();
      backend
        ..auditResult = result
        ..auditGate = gate
        ..auditError = error;
      await tester.pumpWidget(
        TunedeckApp(
          backend: backend,
          player: player,
          downloads: downloads,
          youtubeAvailable: true,
        ),
      );
      await tester.pump();
      return backend;
    }

    const quiet = AuditResult(
      checked: 5,
      redownloaded: 0,
      retagged: 2,
      flagged: 0,
    );
    const busy = AuditResult(
      checked: 5,
      redownloaded: 1,
      retagged: 0,
      flagged: 1,
    );

    testWidgets('runs once: true in the background, never blocking', (
      tester,
    ) async {
      final gate = Completer<void>();
      final b = await launch(tester, busy, gate: gate.future);
      expect(find.text('Downloads'), findsOneWidget, reason: 'UI is up');
      expect(b.auditModes, [true]);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text(auditSummary(busy)), findsOneWidget);
      await flush(tester);
    });

    testWidgets('no snackbar when nothing was re-downloaded or flagged', (
      tester,
    ) async {
      await launch(tester, quiet);
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
      await flush(tester);
    });

    testWidgets('no snackbar when the core skipped it', (tester) async {
      await launch(
        tester,
        const AuditResult(
          checked: 0,
          redownloaded: 1,
          retagged: 0,
          flagged: 1,
          skipped: true,
        ),
      );
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
      await flush(tester);
    });

    testWidgets('an old core (unknown method) stays silent', (tester) async {
      await launch(
        tester,
        busy,
        error: const BackendException(ErrorCode.badParams, 'unknown method'),
      );
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
      await flush(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('not run where YouTube is unavailable', (tester) async {
      init();
      await tester.pumpWidget(
        TunedeckApp(
          backend: backend,
          player: player,
          downloads: downloads,
          youtubeAvailable: false,
        ),
      );
      await tester.pump();
      expect(backend.auditModes, isEmpty);
      await flush(tester);
    });
  });
}
