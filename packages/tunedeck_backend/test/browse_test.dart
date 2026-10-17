import 'package:test/test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Answers each method from [replies]; records every call.
class _Table implements Transport {
  _Table(this.replies);
  final Map<String, Json> replies;
  final List<(String, Json)> calls = [];

  Json paramsOf(String method) => calls.lastWhere((c) => c.$1 == method).$2;

  @override
  Future<Json> call(String method, Json params) async {
    calls.add((method, params));
    return replies[method] ?? const {};
  }
}

const _track = {
  'video_id': 'v1',
  'title': 'Song',
  'artists': ['A', 'B', 'C'],
  'artist_ids': ['UCa', null, 'UCc'],
  'channel_id': 'UCchan',
  'live': true,
};
const _album = {'browse_id': 'MPRE1', 'kind': 'album', 'title': 'Alb'};
const _ytPlaylist = {'browse_id': 'PLyt', 'kind': 'yt_playlist', 'title': 'P'};
const _channel = {'browse_id': 'UCchan', 'kind': 'channel', 'title': 'Ch'};

void main() {
  test('Track: artist_ids, channel_id, live; links skip null ids', () {
    final t = Track.fromJson(_track);
    expect(t.artistIds, ['UCa', null, 'UCc']);
    expect(t.channelId, 'UCchan');
    expect(t.live, isTrue);
    expect(t.artistLinks, [('A', 'UCa'), ('C', 'UCc')]);
    const bare = Track(videoId: 'x', title: 'x', artists: ['A', 'B']);
    expect(
      (bare.artistIds.length, bare.channelId, bare.live),
      (0, null, false),
    );
    expect(bare.artistLinks, isEmpty);
    // Mismatched lengths pair up to the shorter list.
    const short = Track(
      videoId: 'x',
      title: 'x',
      artists: ['A'],
      artistIds: ['UCa', 'UCb'],
    );
    expect(short.artistLinks, [('A', 'UCa')]);
  });

  test('StreamInfo live + source; Collection wire kinds', () {
    final s = StreamInfo.fromJson(const {
      'url': 'u',
      'title': 't',
      'live': true,
      'source': 'innertube',
    });
    expect((s.live, s.source), (true, 'innertube'));
    final plain = StreamInfo.fromJson(const {'url': 'u', 'title': 't'});
    expect((plain.live, plain.source), (false, null));
    expect(Collection.fromJson(_ytPlaylist).kind, CollectionKind.ytPlaylist);
    expect(Collection.fromJson(_channel).kind, CollectionKind.channel);
    for (final k in CollectionKind.values) {
      expect(CollectionKind.parse(k.wire), k);
    }
    expect(CollectionKind.ytPlaylist.wire, 'yt_playlist');
  });

  test(
    'artist, artist_section, channel, search_youtube, browse wire',
    () async {
      final t = _Table({
        'artist': {
          'id': 'UCa',
          'name': 'Artist',
          'thumbnail': 'th',
          'subscribers': '1.2M',
          'sections': [
            {
              'key': 'songs',
              'title': 'Songs',
              'items': [_track],
              'collections': <Object?>[],
              'more': true,
            },
            {
              'key': 'albums',
              'title': 'Albums',
              'items': <Object?>[],
              'collections': [_album],
              'more': false,
            },
            {'key': 'merch', 'title': 'Merch', 'more': false},
            {'key': 'collabs', 'title': 'Collabs', 'more': true},
          ],
        },
        'artist_section': {
          'items': [_track, _track],
          'collections': [_album],
        },
        'channel': {
          'title': 'Ch',
          'items': [_track],
          'collections': [_ytPlaylist],
          'next_page': 1,
        },
        'search_youtube': {
          'items': [_track],
          'collections': [_channel],
        },
        'browse': {
          'title': 'P',
          'items': [_track],
        },
      });
      final b = JsonBackend(t);
      final page = await b.artist('UCa');
      expect(t.paramsOf('artist'), {'artist_id': 'UCa'});
      expect(
        (page.id, page.name, page.thumbnail, page.subscribers),
        ('UCa', 'Artist', 'th', '1.2M'),
      );
      expect(
        [for (final s in page.sections) s.key],
        [
          ArtistSectionKey.songs,
          ArtistSectionKey.albums,
          ArtistSectionKey.collabs,
        ],
      );
      expect(page.sections.first.items.single.videoId, 'v1');
      expect(page.sections.first.more, isTrue);
      expect(page.sections[1].collections.single.kind, CollectionKind.album);
      expect(page.sections.last.items, isEmpty);

      final all = await b.artistSection('UCa', ArtistSectionKey.singles);
      expect(t.paramsOf('artist_section'), {
        'artist_id': 'UCa',
        'section': 'singles',
      });
      expect((all.items.length, all.collections.length), (2, 1));

      final ch = await b.channel('UCchan', ChannelTab.live, page: 2);
      expect(t.paramsOf('channel'), {
        'channel_id': 'UCchan',
        'tab': 'live',
        'page': 2,
      });
      expect((ch.title, ch.items.length, ch.nextPage), ('Ch', 1, 1));
      expect(ch.collections.single.kind, CollectionKind.ytPlaylist);

      final hits = await b.searchYoutube('q', filter: YoutubeFilter.channels);
      expect(t.paramsOf('search_youtube'), {
        'query': 'q',
        'filter': 'channels',
      });
      expect(hits.collections.single.kind, CollectionKind.channel);
      await b.searchYoutube('q');
      expect(t.paramsOf('search_youtube'), {'query': 'q', 'filter': 'videos'});

      await b.browse('PLyt', CollectionKind.ytPlaylist);
      expect(t.paramsOf('browse'), {
        'browse_id': 'PLyt',
        'kind': 'yt_playlist',
      });
    },
  );

  test(
    'channel: null next_page is the last page; missing tab is empty',
    () async {
      final b = JsonBackend(
        _Table({
          'channel': {'title': '', 'items': <Object?>[], 'next_page': null},
        }),
      );
      final last = await b.channel('UCchan', ChannelTab.videos);
      expect(
        (last.title, last.nextPage, last.collections.length),
        ('', null, 0),
      );
    },
  );

  test('FakeBackend: artist page, sections, channel pages, searches', () async {
    final b = FakeBackend();
    final page = await b.artist(FakeBackend.artistId);
    expect(page.name, 'Fake Artist');
    final keys = [for (final s in page.sections) s.key];
    expect(keys, ArtistSectionKey.values);
    final collabs = page.sections.last;
    expect((collabs.items.length, collabs.more), (0, true));
    final songs = await b.artistSection(FakeBackend.artistId, .songs);
    expect(songs.items.length, greaterThan(page.sections.first.items.length));
    expect((await b.artistSection(FakeBackend.artistId, .collabs)).items, [
      isA<Track>().having((t) => t.artistLinks.length, 'links', 2),
    ]);
    expect(
      (await b.artistSection(FakeBackend.artistId, .related)).collections,
      everyElement(
        isA<Collection>().having((c) => c.kind, 'kind', CollectionKind.artist),
      ),
    );
    await expectLater(b.artist('nope'), throwsA(isA<BackendException>()));

    final first = await b.channel(FakeBackend.channelId, .videos);
    expect(first.nextPage, 1);
    final second = await b.channel(FakeBackend.channelId, .videos, page: 1);
    expect(second.nextPage, isNull);
    final ids = {
      for (final t in [...first.items, ...second.items]) t.videoId,
    };
    expect(ids, hasLength(first.items.length + second.items.length));
    final live = await b.channel(FakeBackend.channelId, .live);
    expect(live.items.first.live, isTrue);
    final lists = await b.channel(FakeBackend.channelId, .playlists);
    expect(lists.collections.single.kind, CollectionKind.ytPlaylist);
    await expectLater(
      b.channel('nope', .videos),
      throwsA(isA<BackendException>()),
    );

    final videos = await b.searchYoutube('Fake');
    expect(videos.items, hasLength(5));
    expect(videos.items.every((t) => t.channelId != null), isTrue);
    final chans = await b.searchYoutube('Fake', filter: .channels);
    expect(chans.collections.single.kind, CollectionKind.channel);
    final pls = await b.searchYoutube('Fake', filter: .playlists);
    expect(pls.collections.single.kind, CollectionKind.ytPlaylist);
    final (title, items) = await b.browse(
      pls.collections.single.browseId,
      .ytPlaylist,
    );
    expect((title, items.length), (pls.collections.single.title, 5));
    // Every fake row the new screens show can actually be played.
    for (final t in [...songs.items, ...first.items, ...live.items]) {
      expect((await b.extractAudio(t.videoId)).url, isNotEmpty);
    }
  });
}
