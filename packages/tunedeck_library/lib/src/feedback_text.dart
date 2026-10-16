/// User-facing text for failures and track metadata.
library;

import 'package:tunedeck_backend/tunedeck_backend.dart';

/// One-line message for a failed action.
String errorText(Object error) {
  if (error is BackendException) {
    return switch (error.code) {
      ErrorCode.youtubeUnavailable => 'YouTube unavailable on this device',
      ErrorCode.notLoggedIn => 'Log in to YouTube Music first',
      _ => error.message,
    };
  }
  return '$error';
}

/// `m:ss` (or `h:mm:ss`) for a duration in seconds.
String formatDuration(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// "Artist, Artist · Album · 3:21" subtitle for a track row.
String trackSubtitle(Track t) => [
  if (t.artists.isNotEmpty) t.artists.join(', '),
  ?t.album,
  if (t.durationS != null) formatDuration(t.durationS!),
].join(' · ');
