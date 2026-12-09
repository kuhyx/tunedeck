import 'package:test/test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Answers each method from [replies]; records the last call.
class _Table implements Transport {
  _Table(this.replies);
  final Map<String, Json> replies;
  final List<(String, Json)> calls = [];

  @override
  Future<Json> call(String method, Json params) async {
    calls.add((method, params));
    return replies[method] ?? const {};
  }
}

const _track = {'video_id': 'v1', 'title': 'Song', 'artists': <Object?>[]};
const _playlist = {'id': 'PL', 'title': 'P', 'count': 2, 'thumbnail': 't'};
const _feed = {'url': 'https://f', 'title': 'F', 'author': 'A'};
const _episode = {
  'guid': 'g',
  'feed_url': 'https://f',
  'title': 'E',
  'audio_url': 'https://f/1.mp3',
};
const _job = {'job_id': 'j', 'state': 'done', 'progress': 1, 'path': '/m'};

void main() {
  test('every JsonBackend method maps names, params and shapes', () async {
    final t = _Table({
      'capabilities': {'youtube_available': true, 'ytdlp_version': '1'},
      'ytdlp_version': {'version': '1'},
      'ytdlp_update': {'version': '2', 'updated': true},
      'auth_status': {'logged_in': true, 'account_name': 'K'},
      'auth_set_cookies': {'logged_in': false},
      'search_youtube': {
        'items': [_track],
      },
      'home': {
        'sections': [
          {
            'title': 'S',
            'items': [_track],
          },
        ],
      },
      'liked_songs': {
        'items': [_track],
      },
      'library_playlists': {
        'items': [_playlist],
      },
      'playlist': {
        'playlist': _playlist,
        'items': [_track],
      },
      'create_playlist': {'id': 'PL2'},
      'extract_audio': {
        'url': 'https://g',
        'headers': {'User-Agent': 'x'},
        'title': 'T',
        'duration_s': 3,
        'thumbnail': 'th',
        'mime': 'audio/mp4',
        'live': true,
        'source': 'innertube',
      },
      'download_start': _job,
      'download_status': _job,
      'downloads_list': {
        'items': [
          {'path': '/m', 'title': 'L', 'source': 'rss', 'duration_s': 9},
        ],
      },
      'rss_search': {
        'items': [_feed],
      },
      'rss_subscribe': {'feed': _feed},
      'rss_subscriptions': {
        'items': [_feed],
      },
      'rss_episodes': {
        'items': [_episode],
      },
    });
    final b = JsonBackend(t);
    expect((await b.capabilities()).ytdlpVersion, '1');
    expect(await b.ytdlpVersion(), '1');
    expect(await b.ytdlpUpdate(), '2');
    expect((await b.authStatus()).accountName, 'K');
    expect((await b.authSetCookies('c')).loggedIn, isFalse);
    expect((await b.searchYoutube('q')).items.single.videoId, 'v1');
    expect((await b.home()).single.items.single.title, 'Song');
    expect(await b.likedSongs(limit: 3), hasLength(1));
    expect((await b.libraryPlaylists()).single.count, 2);
    final (pl, items) = await b.playlist('PL');
    expect((pl.thumbnail, items.length), ('t', 1));
    await b.rateSong('v1', Rating.dislike);
    expect(await b.createPlaylist('New', description: 'd'), 'PL2');
    await b.addPlaylistItems('PL', ['v1']);
    await b.removePlaylistItems('PL', ['v1']);
    await b.addHistoryItem('v1');
    final info = await b.extractAudio('v1', mode: ExtractMode.fast);
    expect(
      (info.headers['User-Agent'], info.mime, info.durationS),
      ('x', 'audio/mp4', 3),
    );
    expect((info.live, info.source), (true, 'innertube'));
    expect(t.calls.last.$2, {'video_id': 'v1', 'mode': 'fast'});
    expect((await b.downloadTrack('v1')).path, '/m');
    expect((await b.downloadStatus('j')).state, JobState.done);
    expect((await b.downloadsList()).single.durationS, 9);
    expect((await b.rssSearch('q')).single.author, 'A');
    expect((await b.rssSubscribe('https://f')).title, 'F');
    await b.rssUnsubscribe('https://f');
    expect(await b.rssSubscriptions(), hasLength(1));
    expect((await b.rssEpisodes('https://f', refresh: true)).single.guid, 'g');
    expect(
      [for (final c in t.calls) c.$1],
      containsAll([
        'rate_song',
        'add_playlist_items',
        'remove_playlist_items',
        'add_history_item',
        'rss_unsubscribe',
      ]),
    );
    expect(t.calls.last.$2, {'feed_url': 'https://f', 'refresh': true});
  });

  test('FakeBackend: library, playlists, history, auth, errors', () async {
    final b = FakeBackend();
    expect(await b.ytdlpVersion(), isNotNull);
    expect(await b.ytdlpUpdate(), isNotEmpty);
    expect((await b.authSetCookies('SAPISID=1')).loggedIn, isTrue);
    expect(await b.searchMusic('song 2', MusicFilter.songs), hasLength(1));
    expect((await b.searchYoutube('Fake')).items, hasLength(5));
    expect((await b.home()).single.items, hasLength(5));
    expect(await b.likedSongs(limit: 1), hasLength(1));
    expect(await b.libraryPlaylists(), hasLength(1));
    final id = await b.createPlaylist('Mine');
    await b.addPlaylistItems(id, ['fake-4', 'fake-5']);
    await b.removePlaylistItems(id, ['fake-4']);
    expect((await b.playlist(id)).$2.single.videoId, 'fake-5');
    await b.rateSong('fake-1', Rating.indifferent);
    await b.addHistoryItem('fake-2');
    expect(b.history, ['fake-2']);
    expect((await b.extractAudio('fake-3')).title, 'Fake song 3');
    final (other, _) = await b.browse('MPRE-other', CollectionKind.album);
    expect(other, 'MPRE-other');
    await expectLater(b.extractAudio('nope'), throwsA(isA<BackendException>()));
    await expectLater(b.playlist('PLx'), throwsA(isA<BackendException>()));
    await expectLater(
      b.downloadStatus('nope'),
      throwsA(isA<BackendException>()),
    );
    await b.authLogout();
    expect((await b.authStatus()).accountName, isNull);
    expect(
      const BackendException(ErrorCode.network, 'x').toString(),
      'BackendException(network): x',
    );
    await expectLater(b.likedSongs(), throwsA(isA<BackendException>()));
    final rss = FakeBackend(youtubeAvailable: false);
    expect((await rss.capabilities()).ytdlpVersion, isNull);
    await expectLater(rss.ytdlpUpdate(), throwsA(isA<BackendException>()));
    expect((await rss.rssSearch('x')).single.title, 'Show x');
    final feed = await rss.rssSubscribe('https://f');
    expect(await rss.rssSubscriptions(), [feed]);
    await rss.rssUnsubscribe('https://f');
    expect(await rss.rssSubscriptions(), isEmpty);
    final ep = (await rss.rssEpisodes('https://f')).first;
    expect((await rss.downloadEpisode(ep)).state, JobState.done);
  });

  test(
    'a playlist row without an id or title does not throw (a1c79313)',
    () async {
      final b = JsonBackend(
        _Table({
          'library_playlists': {
            'items': [
              {'title': 'no id'},
              {'id': 'PL'},
            ],
          },
          'playlist': {
            'playlist': {'id': null, 'title': null},
            'items': <Object?>[],
          },
        }),
      );
      final lib = await b.libraryPlaylists();
      expect((lib.single.id, lib.single.title), ('PL', ''));
      final (pl, _) = await b.playlist('PLX');
      expect((pl.id, pl.title), ('PLX', ''));
    },
  );
}
