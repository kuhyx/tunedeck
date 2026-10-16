import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

Future<void> pumpHome(
  WidgetTester tester,
  FlakyBackend backend, {
  PlayTracks? onPlay,
  VoidCallback? onLogin,
}) => pumpApp(
  tester,
  HomeScreen(
    backend: backend,
    onPlayTracks: onPlay ?? (_, _) {},
    onLogin: onLogin,
  ),
);

void main() {
  testWidgets('renders sections and plays from the tapped row', (tester) async {
    List<Track>? queue;
    int? index;
    await pumpHome(
      tester,
      FlakyBackend(),
      onPlay: (q, i) {
        queue = q;
        index = i;
      },
    );
    expect(find.text('Quick picks'), findsOneWidget);
    expect(find.text('Fake song 1'), findsOneWidget);
    await tester.tap(find.text('Fake song 3'));
    expect(index, 2);
    expect(queue, hasLength(5));
  });

  testWidgets('pull to refresh reloads', (tester) async {
    final backend = FlakyBackend();
    await pumpHome(tester, backend);
    await tester.fling(find.text('Fake song 1'), const Offset(0, 400), 1000);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(backend.calls.where((c) => c.startsWith('home')), hasLength(2));
  });

  testWidgets('empty home', (tester) async {
    await pumpHome(tester, FlakyBackend()..empty = true);
    expect(find.text('Nothing here yet'), findsOneWidget);
  });

  testWidgets('not logged in shows banner', (tester) async {
    var logins = 0;
    await pumpHome(
      tester,
      FlakyBackend(loggedIn: false),
      onLogin: () => logins++,
    );
    await tester.tap(find.text('Log in'));
    expect(logins, 1);
  });

  testWidgets('youtube unavailable', (tester) async {
    await pumpHome(tester, FlakyBackend(youtubeAvailable: false));
    expect(find.text('YouTube unavailable on this device'), findsOneWidget);
  });
}
