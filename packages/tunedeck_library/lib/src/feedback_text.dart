/// User-facing text for failures and track metadata.
library;

import 'package:tunedeck_backend/tunedeck_backend.dart';

/// One-line message for a failed action. A `ParallelWaitError` is
/// unwrapped to the first error it holds and a network Android blocked gets
/// [networkBlockedText]; [rawErrorText] keeps the verbatim error.
String errorText(Object error) {
  final e = unwrapError(error);
  if (e is BackendException) {
    return switch (e.code) {
      ErrorCode.youtubeUnavailable => 'YouTube unavailable on this device',
      ErrorCode.notLoggedIn => 'Log in to YouTube Music first',
      _ => describeError(e),
    };
  }
  return describeError(e);
}

/// `m:ss` (or `h:mm:ss`) for a duration in seconds.
String formatDuration(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// YouTube-style short count: 999, 1.2K, 12K, 1.5M, 2B (rounded down).
String formatCount(int n) {
  const scales = [(1000000000, 'B'), (1000000, 'M'), (1000, 'K')];
  for (final (size, suffix) in scales) {
    if (n >= size) {
      final tenths = n * 10 ~/ size;
      final text = tenths < 100 && tenths % 10 != 0
          ? '${tenths ~/ 10}.${tenths % 10}'
          : '${tenths ~/ 10}';
      return '$text$suffix';
    }
  }
  return '$n';
}

String _plural(int n, String unit) => '$n $unit${n == 1 ? '' : 's'}';

/// "3 years ago" for [when] seen at [now], in its largest whole unit.
String formatAge(DateTime when, DateTime now) {
  final d = now.difference(when);
  final days = d.inDays;
  final (n, unit) = switch (d) {
    _ when days >= 365 => (days ~/ 365, 'year'),
    _ when days >= 30 => (days ~/ 30, 'month'),
    _ when days >= 7 => (days ~/ 7, 'week'),
    _ when days >= 1 => (days, 'day'),
    _ when d.inHours >= 1 => (d.inHours, 'hour'),
    _ when d.inMinutes >= 1 => (d.inMinutes, 'minute'),
    _ => (0, ''),
  };
  return n == 0 ? 'just now' : '${_plural(n, unit)} ago';
}

/// "Artist · Album · 1.2K views · 3 years ago · 3:21 · 40 comments" for a
/// track row; anything the row does not know is left out.
String trackSubtitle(Track t, {DateTime? now}) => [
  trackByline(t),
  trackStats(t, now: now),
].where((s) => s.isNotEmpty).join(' · ');

/// Whether the row carries search metadata (views / age / comments).
bool hasSearchStats(Track t) =>
    t.viewCount != null || t.published != null || t.commentCount != null;

/// "Artist, Artist · Album": who the row is from.
String trackByline(Track t) =>
    [if (t.artists.isNotEmpty) t.artists.join(', '), ?t.album].join(' · ');

/// "1.2K views · 3 years ago · 3:21 · 40 comments": the row's numbers.
String trackStats(Track t, {DateTime? now}) => [
  if (t.viewCount == 1)
    '1 view'
  else if (t.viewCount case final v?)
    '${formatCount(v)} views',
  if (t.published case final p?) formatAge(p, now ?? DateTime.now()),
  if (t.durationS != null) formatDuration(t.durationS!),
  if (t.commentCount == 1)
    '1 comment'
  else if (t.commentCount case final c?)
    '${formatCount(c)} comments',
].join(' · ');
