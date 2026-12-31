import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_covers/tunedeck_covers.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

class _FailingSettings extends ScriptedBackend {
  bool failGet = true;

  @override
  Future<AppSettings> settings() async =>
      failGet ? throw netError : super.settings();

  @override
  Future<AppSettings> updateSettings({
    bool? autoDownload,
    bool? sponsorblock,
    Map<SponsorCategory, bool>? categories,
    String? encoderUrl,
    String? encoderToken,
  }) async => throw netError;
}

/// `downloads_list` that waits for [gate] while one is set.
class _SlowList extends ScriptedBackend {
  _SlowList({super.script});

  Completer<void>? gate;

  @override
  Future<List<LocalTrack>> downloadsList() async {
    await gate?.future;
    return super.downloadsList();
  }
}

typedef TrackSnapshot = (LocalTrack?,);

const _yt = LocalTrack(
  path: '/m/v1.m4a',
  title: 'V',
  source: TrackSource.youtube,
  videoId: 'v1',
);
const _ep = LocalTrack(
  path: '/m/e.mp3',
  title: 'E',
  source: TrackSource.rss,
  guid: 'g1',
);

void main() {
  group('SettingsController', () {
    test('loads, then updates through the backend', () async {
      final b = ScriptedBackend();
      await b.updateSettings(autoDownload: false);
      final s = SettingsController(b);
      expect(s.value.autoDownload, isTrue); // defaults until loaded
      await s.load();
      expect(s.value.autoDownload, isFalse);
      var notified = 0;
      s.addListener(() => notified++);
      await s.update(categories: {SponsorCategory.intro: false});
      expect(s.value.categoryOn(SponsorCategory.intro), isFalse);
      expect((await b.settings()).categoryOn(SponsorCategory.intro), isFalse);
      await s.update(autoDownload: true, sponsorblock: false);
      expect((s.value.autoDownload, s.value.sponsorblock), (true, false));
      expect(notified, greaterThanOrEqualTo(2));
    });

    test('a failed load keeps defaults; a failed update reverts', () async {
      final b = _FailingSettings();
      final s = SettingsController(b);
      await s.load();
      expect(s.value.autoDownload, isTrue);
      await expectLater(
        s.update(autoDownload: false),
        throwsA(isA<BackendException>()),
      );
      expect(s.value.autoDownload, isTrue);
    });
  });

  group('LocalLibrary', () {
    test('indexes downloads by video id and guid', () async {
      final b = ScriptedBackend()..files.addAll([_yt, _ep]);
      final lib = LocalLibrary(b, DownloadsController(b));
      expect(await lib.copyFor(videoId: 'v1'), same(_yt));
      expect(await lib.copyFor(guid: 'g1'), same(_ep));
      expect(await lib.copyFor(videoId: 'nope'), isNull);
      expect(await lib.copyFor(), isNull);
      expect(lib.hasVideo('v1'), isTrue);
      expect(lib.hasEpisode('g2'), isFalse);
      expect(localCovers.value, {'v1': _yt.path}); // for the covers offline
    });

    testWidgets('reloads when a download finishes', (tester) async {
      final b = ScriptedBackend(script: [doneJob]);
      final dl = DownloadsController(b);
      final lib = LocalLibrary(b, dl);
      await lib.copyFor();
      expect(lib.hasVideo('v1'), isFalse);
      b.files.add(_yt);
      await dl.startTrack('v1');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(lib.hasVideo('v1'), isTrue);
      lib.dispose();
      expect(dl.hasListeners, isFalse);
      dl.dispose();
    });

    testWidgets('a reload in progress never delays a lookup', (tester) async {
      final b = _SlowList(script: [doneJob])..files.add(_yt);
      final dl = DownloadsController(b);
      final lib = LocalLibrary(b, dl);
      expect(await lib.copyFor(videoId: 'v1'), same(_yt)); // first load
      b.gate = Completer<void>();
      await dl.startTrack('v1');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      TrackSnapshot? answer;
      unawaited(lib.copyFor(videoId: 'v1').then((c) => answer = (c,)));
      await tester.pump();
      expect(answer?.$1, same(_yt)); // the old index, not the pending reload
      b.gate!.complete();
      await tester.pump();
      lib.dispose();
      dl.dispose();
    });

    test('a failing list is an empty index', () async {
      final b = ScriptedBackend(failing: {'downloadsList'});
      final lib = LocalLibrary(b, DownloadsController(b));
      expect(await lib.copyFor(videoId: 'v1'), isNull);
    });
  });

  group('DownloadsController keys', () {
    test('a second start for a running item reuses the job', () async {
      final b = ScriptedBackend(script: [running(0.5)]);
      final c = DownloadsController(b);
      final a = await c.startTrack('v', title: 'V');
      final again = await c.startTrack('v');
      expect(identical(a, again), isTrue);
      expect(b.startCalls, 1);
      expect(c.isActive(trackKey('v')), isTrue);
      final e1 = await c.startEpisode(ep1);
      expect(identical(await c.startEpisode(ep1), e1), isTrue);
      expect(c.isActive(episodeKey(ep1.guid)), isTrue);
      expect(b.startCalls, 2);
      c.dispose();
    });

    test('a failed job can be started again', () async {
      final b = ScriptedBackend(failing: {'downloadStart'});
      final c = DownloadsController(b);
      final a = await c.startTrack('v');
      expect(c.isActive(trackKey('v')), isFalse);
      b.failing = {};
      final again = await c.startTrack('v');
      expect(identical(a, again), isFalse);
      c.dispose();
    });
  });
}
