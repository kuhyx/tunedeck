import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

const _dub = LocalTrack(
  path: '/m/a.m4a',
  title: 'Dubbed',
  source: TrackSource.youtube,
  videoId: 'v1',
  acont: 'dubbed-auto',
  aiDub: true,
);
const _orig = LocalTrack(
  path: '/m/a.m4a',
  title: 'Original',
  source: TrackSource.youtube,
  videoId: 'v1',
  acont: 'original',
);

const _counts = AuditResult(
  checked: 7,
  redownloaded: 2,
  retagged: 3,
  flagged: 1,
);

void main() {
  group('download finished with only an AI dub', () {
    late ScriptedBackend b;
    late DownloadsController c;
    late List<LocalTrack> dubs;

    void init(LocalTrack file) {
      b = ScriptedBackend(script: [doneJob])..files.add(file);
      c = DownloadsController(b, timer: (d, f) => Timer(Duration.zero, f));
      dubs = [];
      c.aiDubs.listen(dubs.add);
      addTearDown(c.dispose);
    }

    test('is announced once, with the file (core) title', () async {
      init(_dub);
      await c.startTrack('v1', title: 'Translated row');
      await pumpEventQueue();
      expect(dubs.map((t) => t.title), ['Dubbed']);
      await pumpEventQueue();
      expect(dubs, hasLength(1));
    });

    test('an original track is not announced', () async {
      init(_orig);
      await c.startTrack('v1');
      await pumpEventQueue();
      expect(c.finished, 1);
      expect(dubs, isEmpty);
    });

    test('a failing downloads_list is not announced and not fatal', () async {
      init(_dub);
      b.failing = {'downloadsList'};
      await c.startTrack('v1');
      await pumpEventQueue();
      expect(c.finished, 1);
      expect(dubs, isEmpty);
    });
  });

  testWidgets('Downloads rows show the badge the app builds', (tester) async {
    final b = ScriptedBackend()..files.addAll([_dub, _orig]);
    final c = DownloadsController(b);
    addTearDown(c.dispose);
    await pumpScreen(
      tester,
      DownloadsScreen(
        backend: b,
        downloads: c,
        onPlayLocal: (_, _) {},
        trackBadge: (t) => t.aiDub ? const Text('AI dub') : null,
      ),
    );
    expect(find.text('AI dub'), findsOneWidget);
    expect(find.text('Dubbed'), findsOneWidget);
    expect(find.text('Original'), findsOneWidget);
  });

  group('Settings "Re-check downloads"', () {
    late ScriptedBackend b;

    Widget screen() => SettingsScreen(backend: b, onLogin: () async {});

    testWidgets('shows progress, then the counts', (tester) async {
      b = ScriptedBackend()..auditResult = _counts;
      final gate = Completer<void>();
      b.auditGate = gate.future;
      await pumpScreen(tester, screen());
      final button = find.byIcon(Icons.fact_check_outlined);
      await tester.scrollUntilVisible(button, 100);
      await tester.tap(button);
      await tester.pump();
      expect(find.text('Re-checking downloads…'), findsOneWidget);
      expect(find.byType(AppProgress), findsOneWidget);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(b.auditModes, [false], reason: 'the button never sends once');
      expect(
        find.text(
          'Checked 7 downloads: 2 re-downloaded, 3 re-tagged, '
          '1 only as AI dub',
        ),
        findsOneWidget,
      );
      expect(find.byType(AppProgress), findsNothing);
    });

    testWidgets('an old core (unknown method) shows an error', (tester) async {
      b = ScriptedBackend()
        ..auditError = const BackendException(
          ErrorCode.badParams,
          "unknown method 'audit_downloads'",
        );
      await pumpScreen(tester, screen());
      final button = find.byIcon(Icons.fact_check_outlined);
      await tester.scrollUntilVisible(button, 100);
      await tester.tap(button);
      await tester.pump();
      await tester.pump();
      expect(
        find.text("Re-check failed: unknown method 'audit_downloads'"),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('not offered where YouTube is unavailable', (tester) async {
      b = ScriptedBackend(youtubeAvailable: false);
      await pumpScreen(tester, screen());
      expect(find.byIcon(Icons.fact_check_outlined), findsNothing);
    });
  });
}
