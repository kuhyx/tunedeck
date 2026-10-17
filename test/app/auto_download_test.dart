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
    player = PlayerController(
      TunedeckAudioHandler(
        backend,
        engine,
        localUrlFor: (t) => Uri.file(t.path),
        localCopyFor: localCopyFor(library),
      ),
      backend,
      youtubeAvailable: youtube,
    );
    auto = AutoDownloader(
      player: player,
      downloads: downloads,
      library: library,
      settings: settings,
      youtubeAvailable: youtube,
    );
    addTearDown(() async {
      auto.dispose();
      library.dispose();
      downloads.dispose();
      player.dispose();
      await player.handler.dispose();
    });
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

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
