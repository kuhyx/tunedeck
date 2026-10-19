/// What `extract_audio` answers, and how it may answer.
library;

import 'package:tunedeck_backend/src/music_models.dart' show Json;

/// A resolved audio stream; [headers] must be sent with every request.
class StreamInfo {
  /// Creates stream info.
  const new({
    required this.url,
    required this.title,
    this.headers = const {},
    this.durationS,
    this.thumbnail,
    this.mime,
    this.live = false,
    this.source,
    this.aiDub = false,
  });

  /// Parses the contract's StreamInfo shape.
  factory fromJson(Json j) => StreamInfo(
    url: j['url']! as String,
    title: j['title']! as String,
    headers: (j['headers'] as Map<String, Object?>? ?? const {})
        .cast<String, String>(),
    durationS: j['duration_s'] as int?,
    thumbnail: j['thumbnail'] as String?,
    mime: j['mime'] as String?,
    live: j['live'] as bool? ?? false,
    source: j['source'] as String?,
    aiDub: j['ai_dub'] as bool? ?? false,
  );

  /// Direct media URL.
  final String url;

  /// Display title.
  final String title;

  /// HTTP headers the media server expects.
  final Map<String, String> headers;

  /// Length in seconds.
  final int? durationS;

  /// Thumbnail URL.
  final String? thumbnail;

  /// MIME type.
  final String? mime;

  /// Whether [url] is the HLS manifest of a running live stream.
  final bool live;

  /// Which extractor answered: `innertube` or `ytdlp` (latency logs).
  final String? source;

  /// The only audio YouTube offered was an AI voice-over
  /// (`acont=dubbed-auto`); it plays anyway and the UI says so.
  final bool aiDub;
}

/// How `extract_audio` may answer.
enum ExtractMode {
  /// Direct InnerTube request first, yt-dlp when that has no usable URL.
  auto,

  /// InnerTube only: speculative prefetch must never start a slow yt-dlp run.
  fast,

  /// yt-dlp only: the retry after a player rejected the fast URL.
  ytdlp,
}
