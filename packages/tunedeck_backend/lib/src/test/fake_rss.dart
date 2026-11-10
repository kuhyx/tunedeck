/// RSS half of [FakeBackend], split out to respect the 250-line cap.
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/local_models.dart';

/// In-memory podcast subscriptions with three canned episodes per feed.
mixin FakeRss implements Backend {
  final Map<String, Feed> _subs = {};

  @override
  Future<List<Feed>> rssSearch(String query) async => [
    Feed(url: 'https://example.invalid/$query.rss', title: 'Show $query'),
  ];

  @override
  Future<Feed> rssSubscribe(String feedUrl) async =>
      _subs[feedUrl] = Feed(url: feedUrl, title: 'Show at $feedUrl');

  @override
  Future<void> rssUnsubscribe(String feedUrl) async => _subs.remove(feedUrl);

  @override
  Future<List<Feed>> rssSubscriptions() async => _subs.values.toList();

  @override
  Future<List<Episode>> rssEpisodes(
    String feedUrl, {
    bool refresh = false,
  }) async => [
    for (var i = 1; i <= 3; i++)
      Episode(
        guid: '$feedUrl#$i',
        feedUrl: feedUrl,
        title: 'Episode $i',
        audioUrl: 'https://example.invalid/ep$i.mp3',
        published: DateTime.utc(2026, 10, i),
        durationS: 1800,
      ),
  ];
}
