import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/auto_download.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/fake_engine.dart';

const _ep = Episode(
  guid: 'g1',
  feedUrl: 'https://f',
  title: 'Ep 1',
  audioUrl: 'https://f/1.mp3',
);

void main() {
  late FakeBackend backend;
  late FakeEngine engine;
  late PlayerController player;
  late DownloadsController downloads;
  late LocalLibrary library;
  late SettingsController settings;
  late AutoDownloader auto;

  Future<void> rig(WidgetTester tester, {bool youtube = true}) async {
    backend = FakeBackend(youtubeAvailable: youtube);
    engine = FakeEngine();
    downloads = DownloadsController(backend);
    library = LocalLibrary(backend, downloads);
    settings = SettingsController(backend);
    auto = AutoDownloader(
      downloads: downloads,
      library: library,
      settings: settings,
      youtubeAvailable: youtube,
    );
    player = PlayerController(
      TunedeckAudioHandler(
        backend,
        engine,
        localUrlFor: (t) => Uri.file(t.path),
        localCopyFor: localCopyFor(library),
        downloadAhead: auto.ahead,
      ),
      backend,
      youtubeAvailable: youtube,
    );
    auto.follow(player);
    addTearDown(() async {
      auto.dispose();
      library.dispose();
      downloads.dispose();
      player.dispose();
      await player.handler.dispose();
    });
  }

  /// The song plays on until it counts as kept, and its downloads are done.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(AutoDownloader.kept);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  testWidgets('the next track is fetched once, as a file, and plays from it', (
    tester,
  ) async {
    await rig(tester);
    final [first, second, ...] = backend.tracks;
    await player.playItems([YoutubeItem(first), YoutubeItem(second)]);
    await settle(tester);
    await settle(tester);
    expect(
      {for (final file in await backend.downloadsList()) file.videoId},
      {first.videoId, second.videoId},
    );
    expect(engine.preloads, isEmpty);
    await player.handler.skipToNext();
    await settle(tester);
    expect(player.handler.resolvedUri(YoutubeItem(second))?.scheme, 'file');
    expect(downloads.jobs, hasLength(2));
  });

  testWidgets('a song skipped at once costs no download, nor does its next', (
    tester,
  ) async {
    await rig(tester);
    final [a, b, c, d, ...] = backend.tracks;
    await player.playItems([YoutubeItem(a), YoutubeItem(b)]);
    await tester.pump(AutoDownloader.kept - const Duration(seconds: 1));
    expect(downloads.jobs, isEmpty);
    await player.playItems([YoutubeItem(c), YoutubeItem(d)]);
    await tester.pump(AutoDownloader.kept - const Duration(seconds: 1));
    expect(downloads.jobs, isEmpty);
    await settle(tester);
    expect(
      {for (final entry in downloads.jobs) entry.title},
      {c.title, d.title},
    );
  });

  testWidgets('switched off while a song is tasted: nothing is downloaded', (
    tester,
  ) async {
    await rig(tester);
    final [a, b, ...] = backend.tracks;
    await player.playItems([YoutubeItem(a), YoutubeItem(b)]);
    await tester.pump(const Duration(seconds: 1));
    await settings.update(autoDownload: false);
    await settle(tester);
    expect(downloads.jobs, isEmpty);
  });

  testWidgets('a next track that comes later is fetched at once', (
    tester,
  ) async {
    await rig(tester);
    final [a, b, ...] = backend.tracks;
    await player.playItems([YoutubeItem(a)]);
    await settle(tester);
    await player.enqueue([YoutubeItem(b)]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(downloads.jobs, hasLength(2));
  });

  testWidgets('a next track whose row was shown is fetched as a file too', (
    tester,
  ) async {
    await rig(tester);
    final [first, second, third, ...] = backend.tracks;
    player.handler.trackShown(second);
    await settle(tester);
    await player.playItems([
      for (final t in [first, second]) YoutubeItem(t),
    ]);
    await settle(tester);
    expect(
      {for (final entry in downloads.jobs) entry.title},
      {first.title, second.title},
    );
    // A queue edit asks for the next track again: nothing is fetched twice.
    await player.enqueue([YoutubeItem(third)]);
    await settle(tester);
    expect(downloads.jobs, hasLength(2));
  });

  testWidgets('with downloads off the next track is loaded as a stream', (
    tester,
  ) async {
    await rig(tester);
    await settings.update(autoDownload: false);
    final [first, second, ...] = backend.tracks;
    await player.playItems([YoutubeItem(first), YoutubeItem(second)]);
    await settle(tester);
    expect(engine.preloads, hasLength(1));
    expect(downloads.jobs, isEmpty);
  });

  testWidgets('playing a track downloads it; the next play is local', (
    tester,
  ) async {
    await rig(tester);
    final track = backend.tracks.first;
    await player.playItems([YoutubeItem(track)]);
    await settle(tester);
    final files = await backend.downloadsList();
    expect(files.single.videoId, track.videoId);
    expect(downloads.jobs.single.key, trackKey(track.videoId));
    // Replay: no second download, and it plays from the file.
    await player.playItems([YoutubeItem(track)]);
    await settle(tester);
    expect(await backend.downloadsList(), hasLength(1));
    expect(engine.sources.last.uri, Uri.file(files.single.path));
  });

  testWidgets('episodes too, and only once per item', (tester) async {
    await rig(tester);
    await player.playItems([const EpisodeItem(_ep)]);
    await settle(tester);
    await player.togglePlay();
    await player.togglePlay();
    await settle(tester);
    expect((await backend.downloadsList()).single.guid, 'g1');
  });

  testWidgets('switched off: nothing is downloaded', (tester) async {
    await rig(tester);
    await settings.update(autoDownload: false);
    await player.playItems([YoutubeItem(backend.tracks.first)]);
    await settle(tester);
    expect(await backend.downloadsList(), isEmpty);
  });

  testWidgets('desktop: YouTube skipped, episodes still download', (
    tester,
  ) async {
    await rig(tester, youtube: false);
    await player.playItems([YoutubeItem(backend.tracks.first)]);
    await settle(tester);
    expect(downloads.jobs, isEmpty);
    await player.playItems([const EpisodeItem(_ep)]);
    await settle(tester);
    expect((await backend.downloadsList()).single.guid, 'g1');
  });

  testWidgets('local files are never re-downloaded', (tester) async {
    await rig(tester);
    await player.playItems([
      const LocalItem(
        LocalTrack(path: '/m/x.m4a', title: 'X', source: TrackSource.local),
      ),
    ]);
    await settle(tester);
    expect(downloads.jobs, isEmpty);
  });

  testWidgets('a live stream is never downloaded', (tester) async {
    await rig(tester);
    await player.playItems([
      const YoutubeItem(Track(videoId: 'fake-1', title: 'On air', live: true)),
    ]);
    await settle(tester);
    expect(downloads.jobs, isEmpty);
  });
}
