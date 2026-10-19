/// A persistable picture of the queue, its JSON form and the store seam.
library;

import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/queue_item.dart';

/// The queue as saved: [items] in PLAY order (what the list showed) and
/// [index] into them, so a restore with shuffle off plays the same order.
final class QueueSnapshot {
  /// Creates a snapshot.
  const new({
    required this.items,
    required this.index,
    required this.position,
    this.radioTag,
  });

  /// Parses [toJson]'s output.
  factory fromJson(Json j) => QueueSnapshot(
    items: [
      for (final i in j['items']! as List<Object?>) itemFromJson(i! as Json),
    ],
    index: j['index']! as int,
    position: Duration(microseconds: j['position_us']! as int),
    radioTag: j['radio_tag'] as String?,
  );

  /// Items, play order.
  final List<QueueItem> items;

  /// The current item's position in [items].
  final int index;

  /// Playhead within the current item.
  final Duration position;

  /// Opaque to the player; set while an auto-extending queue (radio) runs
  /// (the app stores the radio playlist id here).
  final String? radioTag;

  /// JSON-safe map (strings, numbers, bools, lists, maps).
  Json toJson() => {
    'items': [for (final i in items) itemToJson(i)],
    'index': index,
    'position_us': position.inMicroseconds,
    'radio_tag': radioTag,
  };
}

/// Where snapshots live; the app supplies the real one.
abstract interface class QueueStore {
  /// The last saved snapshot, if any.
  Future<QueueSnapshot?> load();

  /// Replaces the saved snapshot.
  Future<void> save(QueueSnapshot snapshot);
}

/// In-memory [QueueStore] (tests, or no persistence).
class MemoryQueueStore implements QueueStore {
  /// Every snapshot saved, oldest first.
  final List<QueueSnapshot> saves = [];

  @override
  Future<QueueSnapshot?> load() async => saves.isEmpty ? null : saves.last;

  @override
  Future<void> save(QueueSnapshot snapshot) async => saves.add(snapshot);
}

/// [item] as JSON, tagged by subtype; contract key names for the payloads.
Json itemToJson(QueueItem item) => switch (item) {
  YoutubeItem(:final track, :final originalTitle) => {
    'type': 'youtube',
    'track': _trackJson(track),
    'original_title': originalTitle,
  },
  EpisodeItem(:final episode, :final feed) => {
    'type': 'episode',
    'episode': episode.toJson(),
    'feed': feed == null ? null : _feedJson(feed),
  },
  LocalItem(:final track) => {'type': 'local', 'track': _localJson(track)},
};

/// Inverse of [itemToJson]; a [FormatException] for an unknown type.
QueueItem itemFromJson(Json j) => switch (j['type']) {
  'youtube' => YoutubeItem(
    Track.fromJson(j['track']! as Json),
    originalTitle: j['original_title'] as String?,
  ),
  'episode' => EpisodeItem(
    Episode.fromJson(j['episode']! as Json),
    feed: switch (j['feed']) {
      final Json f => Feed.fromJson(f),
      _ => null,
    },
  ),
  'local' => LocalItem(LocalTrack.fromJson(j['track']! as Json)),
  final type => throw FormatException('unknown queue item type', type),
};

Json _trackJson(Track t) => {
  'video_id': t.videoId,
  'title': t.title,
  'artists': t.artists,
  'album': t.album,
  'duration_s': t.durationS,
  'thumbnail': t.thumbnail,
  'liked': t.liked,
  'set_video_id': t.setVideoId,
  'artist_ids': t.artistIds,
  'channel_id': t.channelId,
  'live': t.live,
};

Json _feedJson(Feed f) => {
  'url': f.url,
  'title': f.title,
  'author': f.author,
  'artwork': f.artwork,
};

Json _localJson(LocalTrack t) => {
  'path': t.path,
  'title': t.title,
  'source': t.source.name,
  'artist': t.artist,
  'album': t.album,
  'duration_s': t.durationS,
  'video_id': t.videoId,
  'guid': t.guid,
  'itag': t.itag,
  'audio_track_id': t.audioTrackId,
  'acont': t.acont,
  'filesize': t.filesize,
  'ai_dub': t.aiDub,
};
