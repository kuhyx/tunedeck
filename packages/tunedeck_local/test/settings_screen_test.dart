import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

void main() {
  late ScriptedBackend b;
  var logins = 0;

  setUp(() {
    b = ScriptedBackend();
    logins = 0;
  });

  SettingsScreen screen() => SettingsScreen(
    backend: b,
    onLogin: () async {
      logins++;
      b.loggedIn = true;
    },
  );

  testWidgets('desktop host hides yt-dlp and login', (tester) async {
    b = _Desktop();
    await pumpScreen(tester, screen());
    expect(
      find.text('YouTube disabled on this device (blocked by design)'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('YouTube: disabled'), findsOneWidget);
    expect(find.bySemanticsLabel('Update yt-dlp (master)'), findsNothing);
    expect(find.bySemanticsLabel('Log in'), findsNothing);
    expect(find.bySemanticsLabel('Log out'), findsNothing);
  });

  testWidgets('shows version, capabilities and account', (tester) async {
    await pumpScreen(tester, screen());
    expect(find.text('2026.10.10.211620'), findsOneWidget);
    expect(find.bySemanticsLabel('YouTube: available'), findsOneWidget);
    expect(find.text('Fake'), findsOneWidget);
  });

  testWidgets('update shows the new version', (tester) async {
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Update yt-dlp (master)'));
    await tester.pump();
    expect(find.text('2026.10.15.000000'), findsOneWidget);
    expect(find.text('Updated to 2026.10.15.000000'), findsOneWidget);
  });

  testWidgets('update error is shown', (tester) async {
    b.failing = {'ytdlpUpdate'};
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Update yt-dlp (master)'));
    await tester.pump();
    expect(find.text('Update failed: boom'), findsOneWidget);
  });

  testWidgets('log out, then log in via callback', (tester) async {
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Log out'));
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel('Not logged in'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Log in'));
    await tester.pump();
    await tester.pump();
    expect(logins, 1);
    expect(find.text('Fake'), findsOneWidget);
  });

  testWidgets('login callback error is reported, status reread', (
    tester,
  ) async {
    b.loggedIn = false;
    await pumpScreen(
      tester,
      SettingsScreen(backend: b, onLogin: () async => throw netError),
    );
    await tester.tap(find.bySemanticsLabel('Log in'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Log in failed: boom'), findsOneWidget);
    expect(find.bySemanticsLabel('Not logged in'), findsOneWidget);
  });

  testWidgets('log out failure is reported', (tester) async {
    b.failing = {'authLogout'};
    await pumpScreen(tester, screen());
    await tester.tap(find.bySemanticsLabel('Log out'));
    await tester.pump();
    expect(find.text('Log out failed: boom'), findsOneWidget);
  });

  testWidgets('load error then retry', (tester) async {
    b.failing = {'capabilities'};
    await pumpScreen(tester, screen());
    expect(find.text('boom'), findsOneWidget);
    b.failing = {};
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Fake'), findsOneWidget);
  });

  testWidgets('launch-time download pending, then the version appears', (
    tester,
  ) async {
    final nv = _NoVersion();
    b = nv;
    await pumpScreen(tester, screen());
    expect(find.byKey(const Key('ytdlp-busy')), findsOneWidget);
    expect(find.bySemanticsLabel('Logged in'), findsOneWidget);
    await tester.pump(versionPollInterval);
    expect(find.byKey(const Key('ytdlp-busy')), findsOneWidget);
    nv
      ..version = '2026.10.16.000000'
      ..versionFails = true;
    await tester.pump(versionPollInterval);
    expect(find.byKey(const Key('ytdlp-busy')), findsOneWidget);
    nv.versionFails = false;
    await tester.pump(versionPollInterval);
    expect(find.text('2026.10.16.000000'), findsOneWidget);
    final calls = nv.versionCalls;
    await tester.pump(versionPollInterval * 3);
    expect(nv.versionCalls, calls, reason: 'polling stops once loaded');
  });

  testWidgets('no version after the poll budget: say how to fix it', (
    tester,
  ) async {
    b = _NoVersion();
    await pumpScreen(tester, screen());
    await tester.pump(versionPollInterval * versionPollLimit);
    final missing = find.byKey(const Key('ytdlp-missing'));
    expect(missing, findsOneWidget);
    expect(tester.widget<Icon>(missing).semanticLabel, ytdlpMissingText);
    await tester.tap(find.bySemanticsLabel('Update yt-dlp (master)'));
    await tester.pump();
    expect(find.text('2026.10.15.000000'), findsOneWidget);
  });

  testWidgets('leaving the screen stops the poll', (tester) async {
    b = _NoVersion();
    await pumpScreen(tester, screen());
    await tester.pumpWidget(const SizedBox());
    await tester.pump(versionPollInterval * 2);
    expect((b as _NoVersion).versionCalls, 1);
  });
}

class _Desktop extends ScriptedBackend {
  _Desktop() : super(youtubeAvailable: false);
}

/// No yt-dlp yet (the launch-time download is still running).
class _NoVersion extends ScriptedBackend {
  String? version;
  bool versionFails = false;
  int versionCalls = 0;

  @override
  Future<String?> ytdlpVersion() async {
    versionCalls++;
    if (versionFails) throw netError;
    return version;
  }

  @override
  Future<AuthStatus> authStatus() async => const AuthStatus(loggedIn: true);
}
