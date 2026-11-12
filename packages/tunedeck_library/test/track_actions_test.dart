import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';
import 'support/rows.dart';

void main() {
  group('like', () {
    testWidgets('flips immediately, then confirms with the backend', (
      tester,
    ) async {
      final b = FlakyBackend()..rateGate = Completer<void>();
      await pumpRow(tester, backend: b);
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      await tester.tap(find.byTooltip('Like'));
      await tester.pump();
      expect(find.byIcon(Icons.favorite), findsOneWidget); // optimistic
      b.rateGate!.complete();
      await tester.pump();
      expect(b.calls, contains('rateSong:fake-3/like'));
      expect(find.byIcon(Icons.favorite), findsOneWidget);
    });

    testWidgets('unlike sends indifferent', (tester) async {
      final b = await pumpRow(tester, track: FlakyBackend().tracks[0]);
      await tester.tap(find.byTooltip('Like'));
      await tester.pump();
      await tester.tap(find.byTooltip('Unlike'));
      await tester.pump();
      expect(b.calls.last, 'rateSong:fake-1/indifferent');
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    });

    testWidgets('rolls back and reports on not_logged_in', (tester) async {
      final b = FlakyBackend()..failures['rateSong'] = notLoggedIn;
      await pumpRow(tester, backend: b);
      await tester.tap(find.byTooltip('Like'));
      await tester.pump();
      await tester.pump();
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      expect(find.text('Log in to YouTube Music first'), findsOneWidget);
    });

    testWidgets('rolls back on youtube_unavailable', (tester) async {
      final b = FlakyBackend()..failures['rateSong'] = ytUnavailable;
      await pumpRow(tester, backend: b);
      await tester.tap(find.byTooltip('Like'));
      await tester.pump();
      await tester.pump();
      expect(find.text('YouTube unavailable on this device'), findsOneWidget);
    });

    testWidgets('uses track.liked and reports changes', (tester) async {
      bool? changed;
      const t = Track(videoId: 'fake-3', title: 'Fake song 3', liked: true);
      await pumpApp(
        tester,
        LikeButton(
          backend: FlakyBackend(),
          track: t,
          onChanged: (v) => changed = v,
        ),
      );
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(changed, isFalse);
    });

    testWidgets('a late failure after dispose is ignored', (tester) async {
      final b = FlakyBackend()
        ..rateGate = Completer<void>()
        ..failures['rateSong'] = networkDown;
      await pumpRow(tester, backend: b);
      await tester.tap(find.byTooltip('Like'));
      await tester.pump();
      await pumpApp(tester, const SizedBox());
      b.rateGate!.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('menu', () {
    testWidgets('tile tap and Play both call onPlay', (tester) async {
      var plays = 0;
      await pumpRow(tester, onPlay: () => plays++);
      await tester.tap(find.text('Fake song 3'));
      expect(plays, 1);
      await openMenu(tester);
      await tester.tap(find.bySemanticsLabel('Play'));
      await tester.pumpAndSettle();
      expect(plays, 2);
    });

    testWidgets('Remove only appears with onRemove', (tester) async {
      await pumpRow(tester);
      await openMenu(tester);
      expect(find.bySemanticsLabel('Remove from playlist'), findsNothing);
    });

    testWidgets('download shows a snackbar', (tester) async {
      final b = await pumpRow(tester);
      await openMenu(tester);
      await tester.tap(find.bySemanticsLabel('Download'));
      await tester.pumpAndSettle();
      expect(b.calls, contains('downloadTrack:fake-3'));
      expect(find.text('Downloading "Fake song 3"'), findsOneWidget);
    });

    testWidgets('download error is reported', (tester) async {
      final b = FlakyBackend()..failures['downloadTrack'] = ytUnavailable;
      await pumpRow(tester, backend: b);
      await openMenu(tester);
      await tester.tap(find.bySemanticsLabel('Download'));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('YouTube unavailable on this device'),
        findsOneWidget,
      );
    });

    testWidgets('failed job reports its error', (tester) async {
      await pumpApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                downloadWithFeedback(context, _FailedJob(), _track),
            child: const Text('go'),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump();
      expect(find.text('disk full'), findsOneWidget);
    });

    testWidgets('a TrackDownloader above routes the download to the app', (
      tester,
    ) async {
      final started = <Track>[];
      await tester.pumpWidget(
        TrackDownloader(
          start: (track) async {
            started.add(track);
            return const DownloadJob(
              jobId: 'j',
              state: JobState.queued,
              progress: 0,
            );
          },
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      downloadWithFeedback(context, _FailedJob(), _track),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump();
      expect(started.single.videoId, _track.videoId);
      expect(find.text('Downloading "T"'), findsOneWidget);
      final w = tester.widget<TrackDownloader>(find.byType(TrackDownloader));
      expect(w.updateShouldNotify(w), isFalse);
    });

    testWidgets('failed job without message falls back', (tester) async {
      await pumpApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                downloadWithFeedback(context, _FailedJob(error: null), _track),
            child: const Text('go'),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Download failed: T'), findsOneWidget);
    });
  });
  testWidgets('thumbnails fall back to a note icon when loading fails', (
    tester,
  ) async {
    await pumpApp(tester, const TrackThumb('https://example.invalid/a.jpg'));
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.music_note), findsOneWidget);
    await pumpApp(tester, const TrackThumb(null));
    expect(find.byIcon(Icons.music_note), findsOneWidget);
  });
}

const _track = Track(videoId: 'fake-1', title: 'T');

class _FailedJob extends FakeBackend {
  _FailedJob({this.error = 'disk full'});

  final String? error;

  @override
  Future<DownloadJob> downloadTrack(String videoId) async => DownloadJob(
    jobId: 'j',
    state: JobState.failed,
    progress: 0,
    error: error,
  );
}
