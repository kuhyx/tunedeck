import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

void main() {
  const tick = Duration(seconds: 1);

  testWidgets('polls every second until done, then stops', (tester) async {
    final b = ScriptedBackend(script: [running(0.3), running(0.7), doneJob]);
    final c = DownloadsController(b);
    var notified = 0;
    c.addListener(() => notified++);
    final entry = await c.startEpisode(ep1);
    expect(c.jobs.single, same(entry));
    expect(entry.job.state, JobState.queued);
    expect(c.jobs.single.title, 'Pilot');
    await tester.pump(tick);
    expect(c.jobs.single.job.progress, 0.3);
    await tester.pump(tick);
    expect(c.jobs.single.job.progress, 0.7);
    await tester.pump(tick);
    expect(c.jobs.single.job.state, JobState.done);
    expect(c.finished, 1);
    await tester.pump(tick * 3);
    expect(b.statusCalls, 3);
    expect(c.active, isEmpty);
    expect(notified, greaterThanOrEqualTo(4));
    c.dispose();
  });

  testWidgets('failed job keeps its error and retry restarts it', (
    tester,
  ) async {
    final b = ScriptedBackend(script: [failedJob]);
    final c = DownloadsController(b);
    await c.startTrack('vid', title: 'Song');
    await tester.pump(tick);
    final e = c.jobs.single;
    expect(e.job.state, JobState.failed);
    expect(e.job.error, 'HTTP 403');
    b.script = [doneJob];
    await c.retry(e);
    expect(b.startCalls, 2);
    expect(c.jobs.single.job.state, JobState.queued);
    await tester.pump(tick);
    expect(c.jobs.single.job.state, JobState.done);
    c.dispose();
  });

  testWidgets('start error becomes a failed, retryable entry', (tester) async {
    final b = ScriptedBackend(failing: {'downloadStart'});
    final c = DownloadsController(b);
    await c.startTrack('vid');
    expect(c.jobs.single.title, 'vid');
    expect(c.jobs.single.job.state, JobState.failed);
    expect(c.jobs.single.job.error, 'boom');
    c.dismiss(c.jobs.single);
    expect(c.jobs, isEmpty);
    c.dispose();
  });

  testWidgets('status error marks the job failed', (tester) async {
    final b = ScriptedBackend(failing: {'downloadStatus'});
    final c = DownloadsController(b);
    await c.startEpisode(ep1);
    await tester.pump(tick);
    expect(c.jobs.single.job.state, JobState.failed);
    expect(c.jobs.single.job.error, 'boom');
    c.dispose();
  });

  testWidgets('a job that starts done is never polled', (tester) async {
    final c = DownloadsController(FakeBackend());
    await c.startEpisode(ep1);
    expect(c.jobs.single.job.state, JobState.done);
    expect(c.finished, 1);
    c.dispose();
  });

  test('uses the injected timer factory and interval', () async {
    Duration? seen;
    void Function()? fire;
    final b = ScriptedBackend(script: [doneJob]);
    final c = DownloadsController(
      b,
      interval: const Duration(milliseconds: 5),
      timer: (d, cb) {
        seen = d;
        fire = cb;
        return Timer(const Duration(days: 1), () {});
      },
    );
    await c.startEpisode(ep1);
    expect(seen, const Duration(milliseconds: 5));
    fire!();
    await Future<void>.delayed(Duration.zero);
    expect(c.jobs.single.job.state, JobState.done);
    c.dispose();
  });

  test('non-backend errors are reported by toString', () async {
    final c = DownloadsController(_Throwing());
    await c.startTrack('x');
    expect(c.jobs.single.job.error, 'Bad state: nope');
    c.dispose();
  });
}

class _Throwing extends FakeBackend {
  @override
  Future<DownloadJob> downloadTrack(String videoId) async =>
      throw StateError('nope');
}
