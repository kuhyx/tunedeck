import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/src/search_arrange.dart';

final _now = DateTime.utc(2026, 10, 20, 12);

Track _t(
  String id, {
  int? views,
  int? comments,
  int? seconds,
  DateTime? published,
}) => Track(
  videoId: id,
  title: id,
  viewCount: views,
  commentCount: comments,
  durationS: seconds,
  published: published,
);

void main() {
  test('formatCount: YouTube-style short counts', () {
    expect(
      [
        0,
        999,
        1000,
        1234,
        12_345,
        999_999,
        1_500_000,
        2_000_000_000,
      ].map(formatCount),
      ['0', '999', '1K', '1.2K', '12K', '999K', '1.5M', '2B'],
    );
  });

  test('formatAge: largest whole unit, singular, future is just now', () {
    String age(Duration d) => formatAge(_now.subtract(d), _now);
    expect(age(Duration.zero), 'just now');
    expect(age(const Duration(seconds: 30)), 'just now');
    expect(age(const Duration(minutes: 1)), '1 minute ago');
    expect(age(const Duration(hours: 5)), '5 hours ago');
    expect(age(const Duration(days: 1)), '1 day ago');
    expect(age(const Duration(days: 13)), '1 week ago');
    expect(age(const Duration(days: 45)), '1 month ago');
    expect(age(const Duration(days: 364)), '12 months ago');
    expect(age(const Duration(days: 3 * 365)), '3 years ago');
    expect(age(const Duration(days: -2)), 'just now');
  });

  test('trackSubtitle: channel, views, age, length, comments; gaps hidden', () {
    final full = Track(
      videoId: 'v',
      title: 'T',
      artists: const ['Chan'],
      viewCount: 1234,
      published: _now.subtract(const Duration(days: 14)),
      durationS: 181,
      commentCount: 1,
    );
    expect(
      trackSubtitle(full, now: _now),
      'Chan · 1.2K views · 2 weeks ago · 3:01 · 1 comment',
    );
    const bare = Track(videoId: 'v', title: 'T', artists: ['Chan']);
    expect(trackSubtitle(bare, now: _now), 'Chan');
    const one = Track(videoId: 'v', title: 'T', viewCount: 1);
    expect(trackSubtitle(one, now: _now), '1 view');
  });

  test('LocalView: orders with unknowns last, minimums hide unknowns', () {
    final rows = [
      _t('a', views: 10, comments: 5, seconds: 100, published: _now),
      _t('b', views: 300, seconds: 2000),
      _t('c', comments: 50, seconds: 600, published: DateTime.utc(2020)),
    ];
    List<String> ids(LocalView v) => [for (final t in v.apply(rows)) t.videoId];
    expect(ids(const LocalView()), ['a', 'b', 'c']);
    expect(ids(const LocalView(order: .views)), ['b', 'a', 'c']);
    expect(ids(const LocalView(order: .comments)), ['c', 'a', 'b']);
    expect(ids(const LocalView(order: .newest)), ['a', 'c', 'b']);
    expect(ids(const LocalView(order: .oldest)), ['c', 'a', 'b']);
    expect(ids(const LocalView(order: .longest)), ['b', 'c', 'a']);
    expect(ids(const LocalView(order: .shortest)), ['a', 'c', 'b']);
    expect(ids(const LocalView(minViews: 100)), ['b']);
    expect(ids(const LocalView(minComments: 10)), ['c']);
    expect(ids(const LocalView(duration: .medium)), ['c']);
    expect(const LocalView().isPlain, isTrue);
    expect(const LocalView(minViews: 1).isPlain, isFalse);
  });
}
