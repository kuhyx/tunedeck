/// Value parsers for the Downloads query (sizes, durations, ages, dates)
/// and the kind a download belongs to.
library;

import 'package:tunedeck_backend/tunedeck_backend.dart';

/// What a download is, for the kind chips and `src:` / `is:`.
enum DownloadKind {
  /// A YouTube download with YouTube Music song metadata (an album).
  ytMusic('YT Music'),

  /// Any other YouTube download (audio of a plain video).
  youtube('YouTube'),

  /// An RSS episode.
  podcast('Podcast'),

  /// An audio file found in the downloads dir that the app did not fetch.
  local('Local');

  new(this.label);

  /// Chip label.
  final String label;
}

/// The kind of [t]. yt-dlp only fills `album` from YouTube Music song
/// metadata, so a YouTube download with an album counts as YT Music (a
/// heuristic: the core does not record which catalogue it came from).
DownloadKind kindOf(LocalTrack t) => switch (t.source) {
  TrackSource.rss => DownloadKind.podcast,
  TrackSource.local => DownloadKind.local,
  TrackSource.youtube when (t.album ?? '').isNotEmpty => DownloadKind.ytMusic,
  TrackSource.youtube => DownloadKind.youtube,
};

/// `src:` / `is:` words for each kind.
const Map<String, DownloadKind> kindWords = {
  'ytm': DownloadKind.ytMusic,
  'ytmusic': DownloadKind.ytMusic,
  'music': DownloadKind.ytMusic,
  'yt': DownloadKind.youtube,
  'youtube': DownloadKind.youtube,
  'video': DownloadKind.youtube,
  'rss': DownloadKind.podcast,
  'pod': DownloadKind.podcast,
  'podcast': DownloadKind.podcast,
  'podcasts': DownloadKind.podcast,
  'local': DownloadKind.local,
  'file': DownloadKind.local,
  'files': DownloadKind.local,
};

const _units = ['B', 'KB', 'MB', 'GB', 'TB'];

/// [bytes] in SI units (1 MB = 1,000,000 B, as `size>1M` reads it):
/// one decimal below 100, none above.
String formatBytes(int bytes) {
  var v = bytes.toDouble();
  var u = 0;
  while (v >= 1000 && u < _units.length - 1) {
    v /= 1000;
    u++;
  }
  if (u == 0) return '$bytes B';
  return '${v.toStringAsFixed(v < 100 ? 1 : 0)} ${_units[u]}';
}

final _size = RegExp(r'^(\d+(?:\.\d+)?)([kmgt])?(i)?b?$', caseSensitive: false);

/// `100M`, `1.5G`, `500KB`, `1MiB` (binary), `123` (bytes); null when
/// malformed.
int? parseSize(String v) {
  final m = _size.firstMatch(v);
  if (m == null || (m[3] != null && m[2] == null)) return null;
  final exp = m[2] == null ? 0 : 'kmgt'.indexOf(m[2]!.toLowerCase()) + 1;
  final base = m[3] == null ? 1000 : 1024;
  var mult = 1;
  for (var i = 0; i < exp; i++) {
    mult *= base;
  }
  return (double.parse(m[1]!) * mult).round();
}

final _part = RegExp(r'(\d+(?:\.\d+)?)([a-z]+)');

/// Sums `<number><unit>` parts (`1h30m`) with [units] (unit -> seconds).
/// Null when anything is left over or a unit is unknown.
double? _compound(String v, Map<String, int> units) {
  final text = v.toLowerCase();
  var at = 0;
  var total = 0.0;
  for (final m in _part.allMatches(text)) {
    final unit = units[m[2]];
    if (m.start != at || unit == null) return null;
    total += double.parse(m[1]!) * unit;
    at = m.end;
  }
  return at == text.length && at > 0 ? total : null;
}

final _clock = RegExp(r'^(?:(\d+):)?(\d+):(\d{2})$');

/// Seconds of `90s`, `2.5m`, `10min`, `1h30m`, `1:30`, `1:00:00`; null when
/// malformed (a bare number has no unit and is malformed too).
int? parseDuration(String v) {
  if (_clock.firstMatch(v) case final RegExpMatch m) {
    final (h, mins, secs) = (
      int.parse(m[1] ?? '0'),
      int.parse(m[2]!),
      int.parse(m[3]!),
    );
    if (secs > 59 || (m[1] != null && mins > 59)) return null;
    return h * 3600 + mins * 60 + secs;
  }
  final s = _compound(v, const {'s': 1, 'm': 60, 'min': 60, 'h': 3600});
  return s?.round();
}

/// An age like `7d`, `3h`, `2w`, `1mo`, `1y` (a month is 30 days, a year
/// 365); null when malformed. `m` is refused: minutes or months?
Duration? parseAge(String v) {
  const units = {'h': 3600, 'd': 86400, 'w': 604800, 'mo': 2592000};
  final s = _compound(v, {...units, 'y': 31536000});
  return s == null ? null : Duration(seconds: s.round());
}

final _date = RegExp(r'^(\d{4})-(\d{2})(?:-(\d{2}))?$');

/// The span `YYYY-MM-DD` (one day) or `YYYY-MM` (one month) covers, in the
/// time zone of [like] (UTC or local); null when malformed or no real date.
(DateTime, DateTime)? parseDateSpan(String v, DateTime like) {
  final m = _date.firstMatch(v);
  if (m == null) return null;
  final (y, mo) = (int.parse(m[1]!), int.parse(m[2]!));
  final d = m[3] == null ? null : int.parse(m[3]!);
  DateTime at(int y, int mo, int d) =>
      like.isUtc ? DateTime.utc(y, mo, d) : DateTime(y, mo, d);
  final start = at(y, mo, d ?? 1);
  if (mo < 1 || mo > 12 || start.month != mo || start.day != (d ?? 1)) {
    return null;
  }
  return (start, d == null ? at(y, mo + 1, 1) : at(y, mo, d + 1));
}
