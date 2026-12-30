import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';

Future<void> pumpLiked(
  WidgetTester tester,
  FlakyBackend backend, {
  PlayTracks? onPlay,
  VoidCallback? onLogin,
}) => pumpApp(
  tester,
  LikedSongsScreen(
    backend: backend,
    onPlayTracks: onPlay ?? (_, _) {},
    onLogin: onLogin,
  ),
);

void main() {
  testWidgets('lists liked songs and plays the tapped one', (tester) async {
    List<Track>? queue;
    int? index;
    await pumpLiked(
      tester,
      FlakyBackend(),
      onPlay: (q, i) {
        queue = q;
        index = i;
      },
    );
    expect(find.text('Fake song 1'), findsOneWidget);
    expect(find.text('Fake song 2'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsNWidgets(2));
    await tester.tap(find.text('Fake song 2'));
    expect(index, 1);
    expect(queue!.map((t) => t.videoId), ['fake-1', 'fake-2']);
  });

  testWidgets('shows loading first', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LikedSongsScreen(
          backend: FlakyBackend(),
          onPlayTracks: (_, _) {},
        ),
      ),
    );
    expect(find.byType(AppProgress), findsOneWidget);
    await tester.pump();
    await tester.pump();
  });

  testWidgets('empty state', (tester) async {
    await pumpLiked(tester, FlakyBackend()..empty = true);
    expect(find.bySemanticsLabel('No liked songs yet'), findsOneWidget);
  });

  testWidgets('not_logged_in shows the banner and Log in works', (
    tester,
  ) async {
    var taps = 0;
    await pumpLiked(
      tester,
      FlakyBackend(loggedIn: false),
      onLogin: () => taps++,
    );
    expect(find.byType(LoggedOutBanner), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Log in'));
    expect(taps, 1);
  });

  testWidgets('youtube_unavailable shows the unavailable state', (
    tester,
  ) async {
    await pumpLiked(tester, FlakyBackend(youtubeAvailable: false));
    expect(
      find.bySemanticsLabel('YouTube unavailable on this device'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Retry'), findsNothing);
  });

  testWidgets('network error offers Retry that reloads', (tester) async {
    final backend = FlakyBackend()..failures['likedSongs'] = networkDown;
    await pumpLiked(tester, backend);
    expect(find.bySemanticsLabel('No connection'), findsOneWidget);
    expect(find.bySemanticsLabel('offline'), findsOneWidget);
    backend.failures.clear();
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Fake song 1'), findsOneWidget);
  });

  testWidgets('non-backend errors get the generic state', (tester) async {
    await pumpApp(
      tester,
      BackendErrorView(error: StateError('boom'), onRetry: () {}),
    );
    expect(find.bySemanticsLabel('Something went wrong'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('boom')), findsOneWidget);
  });

  testWidgets('formatDuration', (tester) async {
    expect(formatDuration(5), '0:05');
    expect(formatDuration(181), '3:01');
    expect(formatDuration(3725), '1:02:05');
  });

  testWidgets('trackSubtitle joins artists, album and length', (t) async {
    expect(
      trackSubtitle(
        const Track(
          videoId: 'a',
          title: 't',
          artists: ['A', 'B'],
          album: 'Al',
          durationS: 61,
        ),
      ),
      'A, B · Al · 1:01',
    );
    expect(trackSubtitle(const Track(videoId: 'a', title: 't')), '');
  });

  testWidgets('errorText maps codes and falls back', (tester) async {
    expect(errorText(ytUnavailable), 'YouTube unavailable on this device');
    expect(errorText(notLoggedIn), 'Log in to YouTube Music first');
    expect(errorText(networkDown), 'offline');
    expect(errorText(StateError('x')), contains('x'));
  });

  testWidgets('LoggedOutBanner shows a custom message', (tester) async {
    var taps = 0;
    await pumpApp(
      tester,
      LoggedOutBanner(onLogin: () => taps++, semanticLabel: 'Sign in to like'),
    );
    expect(find.bySemanticsLabel('Sign in to like'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Log in'));
    expect(taps, 1);
  });

  testWidgets('YoutubeUnavailableView text', (tester) async {
    await pumpApp(tester, const YoutubeUnavailableView());
    expect(
      find.bySemanticsLabel('YouTube unavailable on this device'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.cloud_off), findsOneWidget);
  });
}
