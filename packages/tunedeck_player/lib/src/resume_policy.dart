/// Which items remember where they stopped, under which key, and when an
/// item counts as finished.
library;

import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/queue_item.dart';

/// Videos longer than this resume; shorter ones (music) start at 0.
const Duration kResumeMinLength = Duration(minutes: 20);

/// The resume-point key of [item]: a download shares its source's key, so an
/// episode resumes the same streamed or played from the downloads list.
String resumeKey(QueueItem item) => switch (item) {
  LocalItem(:final track) when track.guid != null => 'rss:${track.guid}',
  LocalItem(:final track) when track.videoId != null => 'yt:${track.videoId}',
  _ => item.id,
};

bool _episode(QueueItem item) => switch (item) {
  EpisodeItem() => true,
  LocalItem(:final track) => track.source == TrackSource.rss,
  YoutubeItem() => false,
};

/// Whether opening [item] should look for a resume point: episodes, and
/// anything not known to be shorter than [kResumeMinLength].
bool mayResume(QueueItem item) {
  if (item.live) return false;
  if (_episode(item)) return true;
  final length = item.duration;
  return length == null || length > kResumeMinLength;
}

/// Whether [item], [length] long once opened, keeps a resume point.
bool remembers(QueueItem item, Duration? length) =>
    !item.live &&
    (_episode(item) || (length != null && length > kResumeMinLength));

/// Played to the end: past 95 % or within the last 30 s.
bool finished(Duration position, Duration? length) {
  if (length == null || length <= Duration.zero) return false;
  return position * 20 >= length * 19 ||
      length - position < const Duration(seconds: 30);
}
