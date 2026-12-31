import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_covers/tunedeck_covers.dart';
import 'package:tunedeck_player/src/widgets/artwork.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/covered_song.dart';
import 'support/fake_engine.dart';
import 'support/harness.dart';
import 'support/scripted_backend.dart';

const _cover = [1, 2, 3];

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('offline_cover');
    path = coveredSong(dir, _cover);
  });
  tearDown(() {
    localCovers.value = const {};
    dir.deleteSync(recursive: true);
  });

  group('the media session', () {
    late ScriptedBackend backend;
    late TunedeckAudioHandler handler;

    setUp(() {
      backend = ScriptedBackend();
      handler = TunedeckAudioHandler(
        backend,
        FakeEngine(),
        localUrlFor: (t) => Uri.file(t.path),
      );
    });
    tearDown(() => handler.dispose());

    Future<void> showsFileCover() async {
      final shown = await handler.mediaItem
          .firstWhere((m) => m?.artUri?.scheme == 'file')
          .timeout(const Duration(seconds: 5));
      expect(shown!.id, handler.currentItem!.id);
      expect(File.fromUri(shown.artUri!).readAsBytesSync(), _cover);
    }

    test('gets the cover inside a downloaded file', () async {
      await handler.setItems([
        LocalItem(
          LocalTrack(path: path, title: 'Song', source: TrackSource.youtube),
        ),
      ]);
      await showsFileCover();
    });

    test('gets it for a YouTube track with a download, only', () async {
      final [first, second, ...] = backend.tracks;
      localCovers.value = {first.videoId: path};
      await handler.setItems([YoutubeItem(first), YoutubeItem(second)]);
      await showsFileCover();
      await handler.skipToNext();
      expect(handler.mediaItem.value!.id, 'yt:${second.videoId}');
      expect(handler.mediaItem.value!.artUri?.scheme, isNot('file'));
    });
  });

  testWidgets('artwork takes the downloaded file once it is known', (
    tester,
  ) async {
    const item = YoutubeItem(Track(videoId: 'v', title: 'T'));
    await tester.pumpWidget(app(const Artwork(item: item, size: 48)));
    expect(find.byType(Image), findsNothing);
    localCovers.value = {'v': path};
    await tester.pump();
    final image = tester.widget<Image>(find.byType(Image)).image;
    expect(image, FileCover(path));
  });
}
