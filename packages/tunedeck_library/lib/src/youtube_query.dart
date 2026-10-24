/// The all-of-YouTube search one set of tab controls describes.
library;

import 'package:tunedeck_backend/tunedeck_backend.dart';

/// The search the tab's controls describe (a new one = a new key).
class YoutubeQuery {
  /// Bundles the server-side choices.
  const new({
    required this.query,
    this.filter = YoutubeFilter.videos,
    this.sort,
    this.uploaded,
    this.duration,
  });

  /// Search text.
  final String query;

  /// Videos / channels / playlists.
  final YoutubeFilter filter;

  /// YouTube's order (videos).
  final YoutubeSort? sort;

  /// YouTube's upload-date filter (videos).
  final YoutubeUploaded? uploaded;

  /// YouTube's length filter (videos).
  final YoutubeDuration? duration;

  /// Identity for widget keys.
  Object get key => (query, filter, sort, uploaded, duration);
}
