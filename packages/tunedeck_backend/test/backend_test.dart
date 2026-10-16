import 'package:test/test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

class _Recorder implements Transport {
  _Recorder(this.reply);
  final Json reply;
  String? method;
  Json? params;

  @override
  Future<Json> call(String method, Json params) async {
    this.method = method;
    this.params = params;
    return reply;
  }
}

const _track = {
  'video_id': 'v1',
  'title': 'Song',
  'artists': ['A', 'B'],
  'album': null,
  'duration_s': 200,
  'thumbnail': null,
  'liked': true,
  'set_video_id': 's1',
};

void main() {
  test('Track.fromJson keeps every field', () {
    final t = Track.fromJson(_track);
    expect(t.videoId, 'v1');
    expect(t.artists, ['A', 'B']);
    expect(t.durationS, 200);
    expect(t.liked, isTrue);
    expect(t.setVideoId, 's1');
  });

  test('Episode round-trips through toJson', () {
    final e = Episode.fromJson(const {
      'guid': 'g',
      'feed_url': 'https://f/rss',
      'title': 'Ep',
      'audio_url': 'https://f/a.mp3',
      'published': '2026-10-01T10:00:00.000Z',
      'duration_s': 60,
      'mime': 'audio/mpeg',
    });
    final again = Episode.fromJson(e.toJson());
    expect(again.published, e.published);
    expect(again.toJson(), e.toJson());
  });

  test('search_music sends filter and parses items', () async {
    final r = _Recorder({
      'items': [_track],
    });
    final items = await JsonBackend(r).searchMusic('q', MusicFilter.podcasts);
    expect(r.method, 'search_music');
    expect(r.params, {'query': 'q', 'filter': 'podcasts'});
    expect(items.single.title, 'Song');
  });

  test('error payload becomes BackendException with code', () async {
    final r = _Recorder({
      'error': {'code': 'youtube_unavailable', 'message': 'blocked'},
    });
    await expectLater(
      JsonBackend(r).home(),
      throwsA(
        isA<BackendException>().having(
          (e) => e.code,
          'code',
          ErrorCode.youtubeUnavailable,
        ),
      ),
    );
  });

  test('unknown error code maps to internal', () async {
    final r = _Recorder({
      'error': {'code': 'weird', 'message': 'x'},
    });
    await expectLater(
      JsonBackend(r).authLogout(),
      throwsA(
        isA<BackendException>().having(
          (e) => e.code,
          'code',
          ErrorCode.internal,
        ),
      ),
    );
  });

  test('download_start for rss sends the episode', () async {
    final r = _Recorder({'job_id': 'j', 'state': 'queued', 'progress': 0});
    const ep = Episode(guid: 'g', feedUrl: 'f', title: 't', audioUrl: 'a');
    final job = await JsonBackend(r).downloadEpisode(ep);
    expect(r.params, {'source': 'rss', 'episode': ep.toJson()});
    expect(job.state, JobState.queued);
  });

  test('FakeBackend covers the interface offline', () async {
    final b = FakeBackend();
    expect((await b.capabilities()).youtubeAvailable, isTrue);
    expect(await b.likedSongs(), isNotEmpty);
    await b.rateSong('fake-3', Rating.like);
    expect((await b.likedSongs()).any((t) => t.videoId == 'fake-3'), isTrue);
    final job = await b.downloadTrack('fake-1');
    expect((await b.downloadStatus(job.jobId)).state, JobState.done);
    expect(await b.downloadsList(), isNotEmpty);
    final offline = FakeBackend(youtubeAvailable: false);
    await expectLater(offline.home(), throwsA(isA<BackendException>()));
  });

  test('search_music collections and browse', () async {
    final r = _Recorder({
      'items': <Object?>[],
      'collections': [
        {'browse_id': 'MPRE1', 'kind': 'album', 'title': 'Alb'},
      ],
    });
    final b = JsonBackend(r);
    final cols = await b.searchCollections('q', MusicFilter.albums);
    expect(r.params, {'query': 'q', 'filter': 'albums'});
    expect(cols.single.kind, CollectionKind.album);
    final r2 = _Recorder({
      'title': 'Alb',
      'items': [_track],
    });
    final (title, items) = await JsonBackend(r2)
        .browse('MPRE1', CollectionKind.album);
    expect(r2.method, 'browse');
    expect(r2.params, {'browse_id': 'MPRE1', 'kind': 'album'});
    expect((title, items.single.videoId), ('Alb', 'v1'));
  });

  test('LocalTrack accepts source local', () {
    final t = LocalTrack.fromJson(const {
      'path': '/m/a.m4a',
      'title': 'a',
      'source': 'local',
    });
    expect(t.source, TrackSource.local);
  });

  test('FakeBackend collections and browse', () async {
    final b = FakeBackend();
    final cols = await b.searchCollections('Fake', MusicFilter.albums);
    final (title, items) = await b.browse(cols.first.browseId, cols.first.kind);
    expect(title, cols.first.title);
    expect(items, isNotEmpty);
  });
}
