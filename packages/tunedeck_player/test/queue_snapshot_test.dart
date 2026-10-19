import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

const _full = Track(
  videoId: 'v1',
  title: 'Song',
  artists: ['A', 'B'],
  album: 'Alb',
  durationS: 200,
  thumbnail: 'https://t/1.jpg',
  liked: true,
  setVideoId: 'set1',
  artistIds: ['UC1', null],
  channelId: 'UCch',
  live: true,
);

final _items = <QueueItem>[
  const YoutubeItem(_full, originalTitle: 'Original'),
  const YoutubeItem(Track(videoId: 'v2', title: 'Bare')),
  EpisodeItem(
    Episode(
      guid: 'g1',
      feedUrl: 'https://f/rss',
      title: 'Ep',
      audioUrl: 'https://f/1.mp3',
      published: DateTime.utc(2026, 1, 2, 3, 4, 5, 6, 7),
      durationS: 3600,
      mime: 'audio/mpeg',
    ),
    feed: const Feed(
      url: 'https://f/rss',
      title: 'Show',
      author: 'Host',
      artwork: 'https://f/a.jpg',
    ),
  ),
  const EpisodeItem(
    Episode(guid: 'g2', feedUrl: 'u', title: 'E2', audioUrl: 'a'),
  ),
  const LocalItem(
    LocalTrack(
      path: '/m/x.m4a',
      title: 'X',
      source: TrackSource.youtube,
      artist: 'Art',
      album: 'Alb',
      durationS: 10,
      videoId: 'v1',
      guid: 'g',
      itag: 140,
      audioTrackId: 'en.4',
      acont: 'original',
      filesize: 1234,
      aiDub: true,
    ),
  ),
  const LocalItem(
    LocalTrack(path: '/m/y.mp3', title: 'Y', source: TrackSource.local),
  ),
];

/// Through a real JSON string, as a store would write it.
QueueSnapshot viaString(QueueSnapshot s) => QueueSnapshot.fromJson(
  jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>,
);

void main() {
  test('every QueueItem subtype round-trips exactly', () {
    final snap = QueueSnapshot(
      items: _items,
      index: 2,
      position: const Duration(milliseconds: 61234),
      radioTag: 'RDAMVM1',
    );
    final back = viaString(snap);
    expect(back.toJson(), snap.toJson());
    expect(back.index, 2);
    expect(back.position, const Duration(milliseconds: 61234));
    expect(back.radioTag, 'RDAMVM1');
    for (var i = 0; i < _items.length; i++) {
      expect(back.items[i].runtimeType, _items[i].runtimeType);
      expect(back.items[i].id, _items[i].id);
      expect(back.items[i].title, _items[i].title);
      expect(back.items[i].artists, _items[i].artists);
      expect(back.items[i].album, _items[i].album);
      expect(back.items[i].artwork, _items[i].artwork);
      expect(back.items[i].duration, _items[i].duration);
      expect(back.items[i].live, _items[i].live);
      expect(back.items[i].sponsorVideoId, _items[i].sponsorVideoId);
    }
    final yt = back.items.first as YoutubeItem;
    expect(yt.originalTitle, 'Original');
    expect(yt.track.artistIds, ['UC1', null]);
    expect((yt.track.liked, yt.track.setVideoId), (true, 'set1'));
    final ep = back.items[2] as EpisodeItem;
    expect(ep.episode.published, DateTime.utc(2026, 1, 2, 3, 4, 5, 6, 7));
    expect(ep.episode.mime, 'audio/mpeg');
    final local = back.items[4] as LocalItem;
    expect(local.track.source, TrackSource.youtube);
    expect(
      (local.track.itag, local.track.acont, local.track.aiDub),
      (140, 'original', true),
    );
    expect((back.items[3] as EpisodeItem).feed, isNull);
  });

  test('itemToJson / itemFromJson are inverse per item', () {
    for (final item in _items) {
      final json = itemToJson(item);
      expect(itemToJson(itemFromJson(json)), json);
    }
    expect(() => itemFromJson(const {'type': 'nope'}), throwsFormatException);
  });

  test('a snapshot without a radio tag round-trips', () {
    const snap = QueueSnapshot(items: [], index: 0, position: Duration.zero);
    expect(viaString(snap).radioTag, isNull);
    expect(viaString(snap).items, isEmpty);
  });

  test('MemoryQueueStore keeps the last snapshot', () async {
    final store = MemoryQueueStore();
    expect(await store.load(), isNull);
    final snap = QueueSnapshot(
      items: _items.take(1).toList(),
      index: 0,
      position: Duration.zero,
    );
    await store.save(snap);
    expect(await store.load(), same(snap));
    expect(store.saves, [same(snap)]);
  });
}
