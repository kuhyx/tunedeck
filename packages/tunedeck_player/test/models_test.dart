import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/playback_state.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

void main() {
  test('YoutubeItem maps to notification metadata', () {
    const item = YoutubeItem(
      Track(
        videoId: 'v1',
        title: 'Song',
        artists: ['A', 'B'],
        album: 'LP',
        durationS: 61,
        thumbnail: 'https://i.invalid/v1.jpg',
      ),
    );
    final m = item.toMediaItem();
    expect(m.id, 'yt:v1');
    expect(m.artist, 'A, B');
    expect(m.album, 'LP');
    expect(m.artUri, Uri.parse('https://i.invalid/v1.jpg'));
    expect(m.duration, const Duration(seconds: 61));
    expect(item.videoId, 'v1');
    final longer = item.toMediaItem(duration: const Duration(seconds: 62));
    expect(longer.duration, const Duration(seconds: 62));
  });

  test('EpisodeItem uses its feed for artist / album / artwork', () {
    const ep = Episode(guid: 'g', feedUrl: 'f', title: 'Ep', audioUrl: 'u');
    const bare = EpisodeItem(ep);
    expect(bare.toMediaItem().artist, isNull);
    expect(bare.duration, isNull);
    expect(bare.videoId, isNull);
    const withFeed = EpisodeItem(
      ep,
      feed: Feed(url: 'f', title: 'Show', artwork: 'https://i.invalid/s'),
    );
    expect(withFeed.id, 'rss:g');
    expect(withFeed.artists, ['Show']);
    expect(withFeed.album, 'Show');
    expect(withFeed.toMediaItem().artUri.toString(), 'https://i.invalid/s');
  });

  test('a downloaded YouTube song shows its video cover', () {
    const item = LocalItem(
      LocalTrack(
        path: '/m/x.m4a',
        title: 'X',
        source: TrackSource.youtube,
        videoId: 'abc',
      ),
    );
    expect(
      item.toMediaItem().artUri.toString(),
      'https://i.ytimg.com/vi/abc/mqdefault.jpg',
    );
  });

  test('LocalItem without a video id has no artwork and uses tags', () {
    const item = LocalItem(
      LocalTrack(
        path: '/m/x.m4a',
        title: 'X',
        source: TrackSource.youtube,
        artist: 'Art',
        album: 'Alb',
        durationS: 10,
      ),
    );
    expect(item.id, 'local:/m/x.m4a');
    expect(item.artists, ['Art']);
    expect(item.album, 'Alb');
    expect(item.artwork, isNull);
    expect(item.duration, const Duration(seconds: 10));
  });

  test('PlayerError message falls back to toString', () {
    expect(PlayerError(null, Exception('boom')).message, contains('boom'));
  });

  test('PlayOrder edge cases', () {
    final o = PlayOrder(random: Random(3));
    expect(o.current, isNull);
    expect(o.next(wrap: true), isNull);
    expect(o.previous(wrap: true), isNull);
    o.setShuffle(on: true); // empty: no-op
    expect(o.shuffled, isTrue);
    o.reset(4, 2); // reset while shuffled keeps the start first
    expect(o.current, 2);
    expect(o.previous(wrap: false), isNull);
    final rest = [
      o.next(wrap: false),
      o.next(wrap: false),
      o.next(wrap: false),
    ];
    expect({...rest, 2}, {0, 1, 2, 3});
    expect(o.next(wrap: false), isNull);
    o
      ..append(1)
      ..setShuffle(on: false)
      ..moveTo(4);
    expect(o.current, 4);
  });

  test('playback state maps every engine state and the busy flag', () {
    PlaybackState build(EngineState s, {bool resolving = false}) =>
        buildPlaybackState(
          playing: true,
          resolving: resolving,
          engineState: s,
          position: Duration.zero,
          queueIndex: 0,
          shuffleMode: AudioServiceShuffleMode.none,
          repeatMode: AudioServiceRepeatMode.none,
        );
    expect(
      [for (final s in EngineState.values) build(s).processingState],
      [
        AudioProcessingState.idle,
        AudioProcessingState.loading,
        AudioProcessingState.buffering,
        AudioProcessingState.ready,
        AudioProcessingState.completed,
      ],
    );
    final busy = build(EngineState.ready, resolving: true);
    expect(busy.processingState, AudioProcessingState.loading);
    expect(busy.controls, [
      MediaControl.skipToPrevious,
      MediaControl.rewind,
      MediaControl.pause,
      MediaControl.fastForward,
      MediaControl.skipToNext,
    ]);
    expect(busy.androidCompactActionIndices, [0, 2, 4]);
  });
}
