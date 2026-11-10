/// All-of-YouTube search half of `FakeBackend`: `search_youtube` rows with
/// views and an age, and `video_details` per seed track.
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/browse_models.dart';
import 'package:tunedeck_backend/src/music_models.dart';
import 'package:tunedeck_backend/src/test/fake_browse.dart';

/// Comments per seed id: an order unlike the views (`fake-n` has n * 1000).
const Map<String, int> fakeComments = {
  'fake-1': 3,
  'fake-2': 500,
  'fake-3': 1,
  'fake-4': 120,
  'fake-5': 20,
};

/// When `fake-n` was uploaded: n weeks before 2026-01-01.
DateTime fakeUploaded(int n) =>
    DateTime.utc(2026).subtract(Duration(days: 7 * n));

/// `searchYoutube` / `videoDetails` over the seed [tracks]; YouTube's sort
/// and duration filter are applied, everything fits on page 0.
mixin FakeSearch implements Backend {
  /// The seed catalogue.
  List<Track> get tracks;

  /// Whether YouTube calls succeed.
  bool get youtubeAvailable;

  void _up() {
    if (!youtubeAvailable) {
      throw const BackendException(ErrorCode.youtubeUnavailable, 'fake');
    }
  }

  int _n(String videoId) => int.tryParse(videoId.split('-').last) ?? 0;

  Track _row(Track t) => Track(
    videoId: t.videoId,
    title: t.title,
    artists: t.artists,
    artistIds: t.artistIds,
    durationS: t.durationS,
    channelId: t.channelId,
    viewCount: _n(t.videoId) * 1000,
    published: fakeUploaded(_n(t.videoId)),
  );

  List<Track> _videos(
    String query,
    YoutubeSort? sort,
    YoutubeDuration? duration,
  ) {
    final rows = [
      for (final t in tracks)
        if (t.title.contains(query) &&
            (duration == null || duration.holds(t.durationS ?? 0)))
          _row(t),
    ];
    switch (sort) {
      case .viewCount:
        rows.sort((a, b) => b.viewCount!.compareTo(a.viewCount!));
      case .uploadDate:
        rows.sort((a, b) => b.published!.compareTo(a.published!));
      case .relevance || null:
        break;
    }
    return rows;
  }

  @override
  Future<Listing> searchYoutube(
    String query, {
    YoutubeFilter filter = YoutubeFilter.videos,
    int page = 0,
    YoutubeSort? sort,
    YoutubeUploaded? uploaded,
    YoutubeDuration? duration,
  }) async {
    _up();
    if (page > 0) {
      return const Listing();
    }
    return switch (filter) {
      .videos => Listing(items: _videos(query, sort, duration)),
      .channels => const Listing(
        collections: [
          Collection(
            browseId: fakeChannelId,
            kind: CollectionKind.channel,
            title: 'Fake Channel',
            subtitle: '1.2K subscribers',
          ),
        ],
      ),
      .playlists => const Listing(collections: [fakeYtPlaylist]),
    };
  }

  @override
  Future<VideoDetails> videoDetails(String videoId) async {
    _up();
    final comments = fakeComments[videoId];
    if (comments == null) {
      throw BackendException(ErrorCode.notFound, videoId);
    }
    final n = _n(videoId);
    return VideoDetails(
      videoId: videoId,
      uploadDate: fakeUploaded(n),
      timestamp: fakeUploaded(n).add(const Duration(hours: 12)),
      viewCount: n * 1000 + 1,
      likeCount: n * 10,
      commentCount: comments,
    );
  }
}
