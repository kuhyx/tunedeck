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

void main() {
  test('Track: view_count and published are optional', () {
    final t = Track.fromJson(const {
      'video_id': 'v',
      'title': 'T',
      'view_count': 1234,
      'published': 1700000000,
    });
    expect(t.viewCount, 1234);
    expect(
      t.published,
      DateTime.fromMillisecondsSinceEpoch(1700000000000, isUtc: true),
    );
    expect(t.published!.isUtc, isTrue);
    final old = Track.fromJson(const {'video_id': 'v', 'title': 'T'});
    expect(
      (old.viewCount, old.published, old.commentCount),
      (null, null, null),
    );
  });

  test('VideoDetails parses; Track.withDetails prefers exact values', () {
    final d = VideoDetails.fromJson(const {
      'video_id': 'v',
      'upload_date': '2008-05-29',
      'timestamp': 1212060266,
      'view_count': 99,
      'like_count': 7,
      'comment_count': 5,
    });
    expect(d.uploadDate, DateTime.utc(2008, 5, 29));
    expect((d.viewCount, d.likeCount, d.commentCount), (99, 7, 5));
    const row = Track(videoId: 'v', title: 'T', viewCount: 50);
    final merged = row.withDetails(d);
    expect(merged.viewCount, 99);
    expect(merged.commentCount, 5);
    expect(
      merged.published,
      DateTime.fromMillisecondsSinceEpoch(1212060266000, isUtc: true),
    );
    final empty = VideoDetails.fromJson(const {'video_id': 'v'});
    expect(empty.uploadDate, isNull);
    // Missing detail fields keep what the row already had.
    expect(row.withDetails(empty).viewCount, 50);
    // Only a date: midnight UTC of that day.
    final dateOnly = VideoDetails.fromJson(const {
      'video_id': 'v',
      'upload_date': '2020-01-02',
    });
    expect(row.withDetails(dateOnly).published, DateTime.utc(2020, 1, 2));
  });

  test('search_youtube wire: page, sort, filters; next_page', () async {
    final t = _Table({
      'search_youtube': {
        'items': [
          {'video_id': 'v', 'title': 'T'},
        ],
        'collections': <Object?>[],
        'next_page': 3,
      },
      'video_details': {'video_id': 'v', 'comment_count': 2},
    });
    final b = JsonBackend(t);
    final page = await b.searchYoutube(
      'q',
      page: 2,
      sort: YoutubeSort.viewCount,
      uploaded: YoutubeUploaded.week,
      duration: YoutubeDuration.long,
    );
    expect(t.paramsOf('search_youtube'), {
      'query': 'q',
      'filter': 'videos',
      'page': 2,
      'sort': 'view_count',
      'uploaded': 'week',
      'duration': 'long',
    });
    expect(page.nextPage, 3);
    await b.searchYoutube('q', sort: YoutubeSort.uploadDate);
    expect(t.paramsOf('search_youtube')['sort'], 'upload_date');
    // Defaults send exactly what old hosts understood.
    await b.searchYoutube('q');
    expect(t.paramsOf('search_youtube'), {'query': 'q', 'filter': 'videos'});
    final d = await b.videoDetails('v');
    expect(t.paramsOf('video_details'), {'video_id': 'v'});
    expect(d.commentCount, 2);
  });

  test('fake: search rows carry views/age; details per id', () async {
    final b = FakeBackend();
    final rows = (await b.searchYoutube('Fake')).items;
    expect(
      rows.every((t) => t.viewCount != null && t.published != null),
      isTrue,
    );
    final d = await b.videoDetails(rows.first.videoId);
    expect(d.commentCount, isNotNull);
    expect(d.uploadDate, isNotNull);
  });
}
