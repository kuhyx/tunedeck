/// RSS and on-device value types mirroring the shapes in DOCS-api.md.
library;

import 'package:tunedeck_backend/src/music_models.dart';

export 'package:tunedeck_backend/src/local_track.dart';

/// An RSS podcast feed.
class Feed {
  /// Creates a feed.
  const new({
    required this.url,
    required this.title,
    this.author,
    this.artwork,
  });

  /// Parses the contract's Feed shape.
  factory fromJson(Json j) => Feed(
    url: j['url']! as String,
    title: j['title']! as String,
    author: j['author'] as String?,
    artwork: j['artwork'] as String?,
  );

  /// Feed URL (the subscription key).
  final String url;

  /// Show title.
  final String title;

  /// Show author.
  final String? author;

  /// Artwork URL.
  final String? artwork;

  /// Parses a JSON list of feeds.
  static List<Feed> listFrom(Object? v) => listOf(v, Feed.fromJson);
}

/// One RSS episode with a direct audio enclosure.
class Episode {
  /// Creates an episode.
  const new({
    required this.guid,
    required this.feedUrl,
    required this.title,
    required this.audioUrl,
    this.published,
    this.durationS,
    this.mime,
  });

  /// Parses the contract's Episode shape.
  factory fromJson(Json j) => Episode(
    guid: j['guid']! as String,
    feedUrl: j['feed_url']! as String,
    title: j['title']! as String,
    audioUrl: j['audio_url']! as String,
    published: switch (j['published']) {
      final String s => DateTime.parse(s),
      _ => null,
    },
    durationS: j['duration_s'] as int?,
    mime: j['mime'] as String?,
  );

  /// Episode guid.
  final String guid;

  /// Owning feed URL.
  final String feedUrl;

  /// Episode title.
  final String title;

  /// Enclosure URL.
  final String audioUrl;

  /// Publication time.
  final DateTime? published;

  /// Length in seconds.
  final int? durationS;

  /// Enclosure MIME type.
  final String? mime;

  /// Serialises back to the contract shape (sent by download_start).
  Json toJson() => {
    'guid': guid,
    'feed_url': feedUrl,
    'title': title,
    'audio_url': audioUrl,
    'published': published?.toIso8601String(),
    'duration_s': durationS,
    'mime': mime,
  };

  /// Parses a JSON list of episodes.
  static List<Episode> listFrom(Object? v) => listOf(v, Episode.fromJson);
}

/// Lifecycle of a download job.
enum JobState {
  /// Waiting to start.
  queued,

  /// Downloading.
  running,

  /// Finished; `path` is set.
  done,

  /// Gave up; `error` is set.
  failed,
}

/// Progress of one background download.
class DownloadJob {
  /// Creates a job snapshot.
  const new({
    required this.jobId,
    required this.state,
    required this.progress,
    this.path,
    this.error,
  });

  /// Parses the contract's DownloadJob shape.
  factory fromJson(Json j) => DownloadJob(
    jobId: j['job_id']! as String,
    state: JobState.values.byName(j['state']! as String),
    progress: (j['progress']! as num).toDouble(),
    path: j['path'] as String?,
    error: j['error'] as String?,
  );

  /// Job id.
  final String jobId;

  /// Current state.
  final JobState state;

  /// 0..1.
  final double progress;

  /// Finished file path.
  final String? path;

  /// Failure message.
  final String? error;
}
