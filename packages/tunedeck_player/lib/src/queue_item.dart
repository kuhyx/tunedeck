/// What the queue holds: YouTube tracks, RSS episodes and local files.
library;

import 'package:audio_service/audio_service.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_covers/tunedeck_covers.dart';

/// One playable queue entry. Sealed so every source is handled explicitly.
sealed class QueueItem {
  const new();

  /// Stable id used for the media notification.
  String get id;

  /// Display title.
  String get title;

  /// Artist / channel / show names.
  List<String> get artists;

  /// Album / show name.
  String? get album;

  /// Artwork URL.
  String? get artwork;

  /// The downloaded file whose own cover can stand in for [artwork] offline.
  String? get coverPath => null;

  /// Length, when known before loading.
  Duration? get duration;

  /// The YouTube video id, for history and likes; `null` otherwise.
  String? get videoId => null;

  /// A stream that is live right now: no length, no seeking.
  bool get live => false;

  /// The video id SponsorBlock segments are looked up by (YouTube items and
  /// downloads of them); `null` for RSS and foreign files.
  String? get sponsorVideoId => videoId;

  /// A copy shown as [title] (YouTube items take the core's untranslated
  /// title once their stream resolves); null when nothing changes.
  QueueItem? retitled(String title) => null;

  /// Metadata for the media notification / lock screen.
  MediaItem toMediaItem({Duration? duration}) => MediaItem(
    id: id,
    title: title,
    artist: artists.isEmpty ? null : artists.join(', '),
    album: album,
    artUri: switch (artwork) {
      final String a => Uri.tryParse(coverRoute(a)),
      _ => null,
    },
    duration: duration ?? this.duration,
  );
}

Duration? _seconds(int? s) => s == null ? null : Duration(seconds: s);

/// A YouTube / YouTube Music track, resolved via `extract_audio` at play time.
final class YoutubeItem extends QueueItem {
  /// Wraps [track]; [originalTitle] overrides its (maybe translated) title.
  const new(this.track, {this.originalTitle});

  /// The track.
  final Track track;

  /// The untranslated title `extract_audio` answered, once known.
  final String? originalTitle;

  @override
  String get id => 'yt:${track.videoId}';

  @override
  String get title => originalTitle ?? track.title;

  /// Only all-of-YouTube rows (with a `channel_id`): a YouTube Music row
  /// already has the clean YTM title, the video's may add "(Official Video)".
  @override
  YoutubeItem? retitled(String title) =>
      title == this.title || track.channelId == null
      ? null
      : YoutubeItem(track, originalTitle: title);

  @override
  List<String> get artists => track.artists;

  @override
  String? get album => track.album;

  @override
  String? get artwork => track.thumbnail;

  @override
  String? get coverPath => localCovers.value[videoId];

  @override
  Duration? get duration => _seconds(track.durationS);

  @override
  String get videoId => track.videoId;

  @override
  bool get live => track.live;
}

/// An RSS episode played straight from its enclosure URL.
final class EpisodeItem extends QueueItem {
  /// Wraps [episode]; [feed] supplies show name and artwork.
  const new(this.episode, {this.feed});

  /// The episode.
  final Episode episode;

  /// Its show, when the caller has it.
  final Feed? feed;

  @override
  String get id => 'rss:${episode.guid}';

  @override
  String get title => episode.title;

  @override
  List<String> get artists => [?feed?.author ?? feed?.title];

  @override
  String? get album => feed?.title;

  @override
  String? get artwork => feed?.artwork;

  @override
  Duration? get duration => _seconds(episode.durationS);
}

/// A finished download on local storage.
final class LocalItem extends QueueItem {
  /// Wraps [track].
  const new(this.track);

  /// The file.
  final LocalTrack track;

  @override
  String get id => 'local:${track.path}';

  @override
  String get title => track.title;

  @override
  List<String> get artists => [?track.artist];

  @override
  String? get album => track.album;

  @override
  String? get artwork => track.thumbnail;

  @override
  String get coverPath => track.path;

  @override
  Duration? get duration => _seconds(track.durationS);

  @override
  String? get sponsorVideoId => track.videoId;
}
