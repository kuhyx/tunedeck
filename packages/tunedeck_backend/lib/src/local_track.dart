/// Downloaded files (`LocalTrack`) and the `audit_downloads` answer.
library;

import 'package:tunedeck_backend/src/music_models.dart';

/// Where a local file came from.
enum TrackSource {
  /// Downloaded from YouTube.
  youtube,

  /// Downloaded from an RSS enclosure.
  rss,

  /// Any other audio file found in the downloads directory.
  local,
}

/// A finished download on local storage.
class LocalTrack {
  /// Creates a local track.
  const new({
    required this.path,
    required this.title,
    required this.source,
    this.artist,
    this.album,
    this.durationS,
    this.videoId,
    this.guid,
    this.itag,
    this.audioTrackId,
    this.acont,
    this.filesize,
    this.aiDub = false,
    this.addedAt,
    this.sizeBytes,
  });

  /// Parses the contract's LocalTrack shape. The audio-track fields are
  /// absent (or null) on entries written before they existed.
  factory fromJson(Json j) => LocalTrack(
    path: j['path']! as String,
    title: j['title']! as String,
    source: TrackSource.values.byName(j['source']! as String),
    artist: j['artist'] as String?,
    album: j['album'] as String?,
    durationS: j['duration_s'] as int?,
    videoId: j['video_id'] as String?,
    guid: j['guid'] as String?,
    itag: j['itag'] as int?,
    audioTrackId: j['audio_track_id'] as String?,
    acont: j['acont'] as String?,
    filesize: j['filesize'] as int?,
    aiDub: j['ai_dub'] as bool? ?? false,
    addedAt: switch (j['added_at']) {
      final int s => DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true),
      _ => null,
    },
    sizeBytes: j['size_bytes'] as int?,
  );

  /// Cover image URL of a YouTube download; null for other files. The one
  /// size every video has that carries no black bars.
  String? get thumbnail => switch (videoId) {
    final String id => 'https://i.ytimg.com/vi/$id/mqdefault.jpg',
    null => null,
  };

  /// Absolute file path.
  final String path;

  /// Display title.
  final String title;

  /// Origin.
  final TrackSource source;

  /// Artist tag.
  final String? artist;

  /// Album tag.
  final String? album;

  /// Length in seconds.
  final int? durationS;

  /// YouTube video id, for YouTube downloads.
  final String? videoId;

  /// Episode guid, for RSS downloads.
  final String? guid;

  /// YouTube itag of the saved audio format.
  final int? itag;

  /// InnerTube `audioTrack.id` (e.g. `en-US.4`); null on the yt-dlp path.
  final String? audioTrackId;

  /// The format's `acont` xtag (`original`, `dubbed`, `dubbed-auto`, ...);
  /// null for an untagged single-track video or an old entry.
  final String? acont;

  /// YouTube's byte size of the saved track (before tagging).
  final int? filesize;

  /// Only an AI voice-over (`acont=dubbed-auto`) existed; saved anyway.
  final bool aiDub;

  /// When the download finished (UTC); a found file's mtime. Null from an
  /// old core.
  final DateTime? addedAt;

  /// The file's size on disk now (unlike [filesize], tags included).
  final int? sizeBytes;

  /// Parses a JSON list of local tracks.
  static List<LocalTrack> listFrom(Object? v) => listOf(v, LocalTrack.fromJson);
}

/// What one `delete_local` call removed.
class DeleteResult {
  /// Creates a result.
  const new({required this.deleted, required this.freedBytes});

  /// Parses `{deleted, freed_bytes}`.
  factory fromJson(Json j) => DeleteResult(
    deleted: j['deleted']! as int,
    freedBytes: j['freed_bytes']! as int,
  );

  /// Files actually removed (one already gone does not count).
  final int deleted;

  /// Sum of the removed files' sizes, plus any shared (Android
  /// `Music/tunedeck/`) copies deleted with them.
  final int freedBytes;
}

/// What one `audit_downloads` pass did.
class AuditResult {
  /// Creates a result.
  const new({
    required this.checked,
    required this.redownloaded,
    required this.retagged,
    required this.flagged,
    this.skipped = false,
  });

  /// Parses `{checked, redownloaded, retagged, flagged, skipped?}`; a
  /// skipped answer may leave the counts out (they read 0).
  factory fromJson(Json j) => AuditResult(
    checked: j['checked'] as int? ?? 0,
    redownloaded: j['redownloaded'] as int? ?? 0,
    retagged: j['retagged'] as int? ?? 0,
    flagged: j['flagged'] as int? ?? 0,
    skipped: j['skipped'] as bool? ?? false,
  );

  /// Nothing checked.
  static const AuditResult none = AuditResult(
    checked: 0,
    redownloaded: 0,
    retagged: 0,
    flagged: 0,
  );

  /// YouTube downloads looked at.
  final int checked;

  /// Re-downloaded in place (an AI dub replaced by the original track).
  final int redownloaded;

  /// Titles corrected to the untranslated original.
  final int retagged;

  /// Still only available as an AI dub.
  final int flagged;

  /// A `once: true` call the core had already run (it owns the marker).
  final bool skipped;
}
