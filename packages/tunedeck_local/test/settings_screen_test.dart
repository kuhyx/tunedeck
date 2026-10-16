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
    expect(find.text('YouTube: disabled'), findsOneWidget);
    expect(find.text('Update yt-dlp (master)'), findsNothing);
    expect(find.text('Log in'), findsNothing);
    expect(find.text('Log out'), findsNothing);
  });

  testWidgets('shows version, capabilities and account', (tester) async {
    await pumpScreen(tester, screen());
    expect(find.text('2026.10.10.211620'), findsOneWidget);
    expect(find.text('YouTube: available'), findsOneWidget);
    expect(find.text('Logged in as Fake'), findsOneWidget);
  });

  testWidgets('update shows the new version', (tester) async {
    await pumpScreen(tester, screen());
    await tester.tap(find.text('Update yt-dlp (master)'));
    await tester.pump();
    expect(find.text('2026.10.15.000000'), findsOneWidget);
    expect(find.text('Updated to 2026.10.15.000000'), findsOneWidget);
  });

  testWidgets('update error is shown', (tester) async {
    b.failing = {'ytdlpUpdate'};
    await pumpScreen(tester, screen());
    await tester.tap(find.text('Update yt-dlp (master)'));
    await tester.pump();
    expect(find.text('Update failed: boom'), findsOneWidget);
  });

  testWidgets('log out, then log in via callback', (tester) async {
    await pumpScreen(tester, screen());
    await tester.tap(find.text('Log out'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Not logged in'), findsOneWidget);
    await tester.tap(find.text('Log in'));
    await tester.pump();
    await tester.pump();
    expect(logins, 1);
    expect(find.text('Logged in as Fake'), findsOneWidget);
  });

  testWidgets('login callback error is reported, status reread', (
    tester,
  ) async {
    b.loggedIn = false;
    await pumpScreen(
      tester,
      SettingsScreen(backend: b, onLogin: () async => throw netError),
    );
    await tester.tap(find.text('Log in'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Log in failed: boom'), findsOneWidget);
    expect(find.text('Not logged in'), findsOneWidget);
  });

  testWidgets('log out failure is reported', (tester) async {
    b.failing = {'authLogout'};
    await pumpScreen(tester, screen());
    await tester.tap(find.text('Log out'));
    await tester.pump();
    expect(find.text('Log out failed: boom'), findsOneWidget);
  });

  testWidgets('load error then retry', (tester) async {
    b.failing = {'capabilities'};
    await pumpScreen(tester, screen());
    expect(find.text('boom'), findsOneWidget);
    b.failing = {};
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Logged in as Fake'), findsOneWidget);
  });

  testWidgets('missing version and nameless account', (tester) async {
    b = _NoVersion();
    await pumpScreen(tester, screen());
    expect(find.text('Not loaded yet'), findsOneWidget);
    expect(find.text('Logged in'), findsOneWidget);
  });
}

class _Desktop extends ScriptedBackend {
  _Desktop() : super(youtubeAvailable: false);
}

class _NoVersion extends ScriptedBackend {
  @override
  Future<String?> ytdlpVersion() async => null;

  @override
  Future<AuthStatus> authStatus() async => const AuthStatus(loggedIn: true);
}
