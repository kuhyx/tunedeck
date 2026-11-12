import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

/// Counts yt-dlp updates; [updateFails] makes them hit the blocked network.
class _Counting extends ScriptedBackend {
  _Counting() {
    failure = blockedError;
  }

  int updates = 0;
  int authCalls = 0;
  bool updateFails = false;

  @override
  Future<String> ytdlpUpdate() async {
    updates++;
    if (updateFails) throw blockedError;
    return '2026.10.15.000000';
  }

  @override
  Future<AuthStatus> authStatus() async {
    authCalls++;
    return super.authStatus();
  }
}

void main() {
  late _Counting b;

  setUp(() => b = _Counting());

  Widget screen({List<Widget> extraTiles = const []}) => SettingsScreen(
    backend: b,
    onLogin: () async => b.loggedIn = true,
    extraTiles: extraTiles,
  );

  testWidgets('YouTube blocked: yt-dlp and local rows still work', (
    tester,
  ) async {
    b.failing = {'authStatus'};
    await pumpScreen(tester, screen());
    expect(find.textContaining('ParallelWaitError'), findsNothing);
    expect(find.bySemanticsLabel('YouTube: available'), findsOneWidget);
    expect(find.text('2026.10.10.211620'), findsOneWidget);
    expect(find.bySemanticsLabel('Re-check downloads'), findsOneWidget);
    // The account section fails in place, with the actionable text.
    expect(find.bySemanticsLabel('YouTube Music account'), findsOneWidget);
    expect(find.text(networkBlockedText), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Update yt-dlp (master)'));
    await tester.pump();
    expect(find.text('Updated to 2026.10.15.000000'), findsOneWidget);
  });

  testWidgets('account Retry reloads only the account', (tester) async {
    b.failing = {'authStatus'};
    await pumpScreen(tester, screen());
    b.failing = {};
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Fake'), findsOneWidget);
    expect(find.text(networkBlockedText), findsNothing);
  });

  testWidgets('a failed version read keeps Update usable', (tester) async {
    b.failing = {'ytdlpVersion'};
    await pumpScreen(tester, screen());
    expect(find.text(networkBlockedText), findsOneWidget);
    expect(find.text('Fake'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Update yt-dlp (master)'));
    await tester.pump();
    expect(find.text('2026.10.15.000000'), findsOneWidget);
  });

  testWidgets('capabilities failure is a row, the rest still loads', (
    tester,
  ) async {
    b.failing = {'capabilities'};
    await pumpScreen(tester, screen());
    expect(find.text(networkBlockedText), findsOneWidget);
    expect(find.bySemanticsLabel('Update yt-dlp (master)'), findsOneWidget);
    b.failing = {};
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('YouTube: available'), findsOneWidget);
  });

  testWidgets('resume reloads a failed account, once per resume', (
    tester,
  ) async {
    keepResumed(tester);
    b.failing = {'authStatus'};
    await pumpScreen(tester, screen());
    final before = b.authCalls;
    await tester.pump(const Duration(seconds: 30));
    expect(b.authCalls, before, reason: 'no retry loop while failing');
    resumeApp(tester);
    await tester.pump();
    expect(b.authCalls, before + 1);
    b.failing = {};
    resumeApp(tester);
    await tester.pump();
    await tester.pump();
    expect(find.text('Fake'), findsOneWidget);
  });

  testWidgets('a network-failed update is retried on the next resume', (
    tester,
  ) async {
    keepResumed(tester);
    b.updateFails = true;
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Update yt-dlp (master)'));
    await tester.pump();
    expect(find.text('Update failed: $networkBlockedText'), findsOneWidget);
    expect(b.updates, 1);
    await tester.pump(const Duration(seconds: 30));
    expect(b.updates, 1, reason: 'no retry without a resume');
    resumeApp(tester);
    await tester.pump();
    expect(b.updates, 2, reason: 'one retry per resume');
    b.updateFails = false;
    resumeApp(tester);
    await tester.pump();
    expect(b.updates, 3);
    expect(find.text('Updated to 2026.10.15.000000'), findsOneWidget);
    resumeApp(tester);
    await tester.pump();
    expect(b.updates, 3, reason: 'a successful update is not repeated');
  });

  testWidgets('a pending update retry survives scrolling the section away', (
    tester,
  ) async {
    keepResumed(tester);
    b.updateFails = true;
    await pumpScreen(
      tester,
      screen(
        extraTiles: [
          for (var i = 0; i < 30; i++) ListTile(title: Text('diag-$i')),
        ],
      ),
    );
    await tester.tap(find.bySemanticsLabel('Update yt-dlp (master)'));
    // Let the ink splash end: while it runs it keeps the row alive anyway.
    await tester.pump(const Duration(seconds: 2));
    await tester.scrollUntilVisible(find.text('diag-29'), 300);
    await tester.pump(const Duration(seconds: 2));
    expect(
      tester.getRect(find.bySemanticsLabel('Update yt-dlp (master)')).bottom,
      lessThan(0),
      reason: 'the section is scrolled out of view',
    );
    resumeApp(tester);
    await tester.pump();
    expect(b.updates, 2);
  });

  testWidgets('extra tiles render under Diagnostics', (tester) async {
    await pumpScreen(
      tester,
      screen(extraTiles: const [ListTile(title: Text('diag-tile'))]),
    );
    await tester.scrollUntilVisible(find.text('diag-tile'), 200);
    expect(find.bySemanticsLabel('Diagnostics'), findsOneWidget);
  });

  testWidgets('no extra tiles, no Diagnostics header', (tester) async {
    await pumpScreen(tester, screen());
    expect(find.bySemanticsLabel('Diagnostics'), findsNothing);
  });
}
