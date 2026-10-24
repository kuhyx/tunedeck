/// `search_youtube` sort / filter choices and pages (`Listing`), and
/// `video_details` (DOCS-api-search.md).
library;

import 'package:tunedeck_backend/src/browse_models.dart';
import 'package:tunedeck_backend/src/music_models.dart';

/// YouTube's own result order for a videos search (`sort`).
enum YoutubeSort {
  /// YouTube's default.
  relevance('relevance'),

  /// Newest first.
  uploadDate('upload_date'),

  /// Most viewed first.
  viewCount('view_count');

  new(this.wire);

  /// The contract value.
  final String wire;
}

/// YouTube's upload-date filter for a videos search (`uploaded`).
enum YoutubeUploaded {
  /// Last hour.
  hour,

  /// Today.
  today,

  /// This week.
  week,

  /// This month.
  month,

  /// This year.
  year,
}

/// YouTube's length filter for a videos search (`duration`).
enum YoutubeDuration {
  /// Under 4 minutes.
  short,

  /// 4 to 20 minutes.
  medium,

  /// Over 20 minutes.
  long;

  /// Whether [seconds] falls in this bucket (YouTube's bounds).
  bool holds(int seconds) => switch (this) {
    .short => seconds < 4 * 60,
    .medium => seconds >= 4 * 60 && seconds <= 20 * 60,
    .long => seconds > 20 * 60,
  };
}

/// What a flat search row lacks, from one full extraction (`video_details`).
class VideoDetails {
  /// Creates details; every field but [videoId] may be unknown.
  const new({
    required this.videoId,
    this.uploadDate,
    this.timestamp,
    this.viewCount,
    this.likeCount,
    this.commentCount,
  });

  /// Parses the contract's VideoDetails shape.
  factory fromJson(Json j) => VideoDetails(
    videoId: j['video_id']! as String,
    uploadDate: _date(j['upload_date']),
    timestamp: epochSeconds(j['timestamp']),
    viewCount: j['view_count'] as int?,
    likeCount: j['like_count'] as int?,
    commentCount: j['comment_count'] as int?,
  );

  /// The video.
  final String videoId;

  /// Upload day (UTC midnight).
  final DateTime? uploadDate;

  /// Exact upload time, when YouTube gave one.
  final DateTime? timestamp;

  /// Total views.
  final int? viewCount;

  /// Likes.
  final int? likeCount;

  /// Comments.
  final int? commentCount;

  static DateTime? _date(Object? v) {
    final parts = v is String ? v.split('-') : const <String>[];
    if (parts.length != 3) {
      return null;
    }
    final [y, m, d] = [for (final p in parts) int.tryParse(p)];
    return y == null || m == null || d == null ? null : DateTime.utc(y, m, d);
  }
}

/// A UTC [DateTime] from epoch seconds (`null` stays `null`).
DateTime? epochSeconds(Object? v) => v is int
    ? DateTime.fromMillisecondsSinceEpoch(v * 1000, isUtc: true)
    : null;

/// Tracks plus collections: `artist_section` / `search_youtube` results.
class Listing {
  /// Creates a listing.
  const new({
    this.items = const [],
    this.collections = const [],
    this.nextPage,
  });

  /// Parses `{items, collections, next_page?}`.
  factory fromJson(Json j) => Listing(
    items: Track.listFrom(j['items']),
    collections: Collection.listFrom(j['collections']),
    nextPage: j['next_page'] as int?,
  );

  /// The page to ask for next (`search_youtube`); `null` = no more.
  final int? nextPage;

  /// Playable rows.
  final List<Track> items;

  /// Openable rows.
  final List<Collection> collections;
}
