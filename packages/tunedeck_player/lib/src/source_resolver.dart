/// Turns a [QueueItem] into something the engine can open.
library;

import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/queue_item.dart';

/// Maps a local file to a playable URI: the file path / content URI on
/// Android, the wrapper's `/media?path=` URL on web.
typedef LocalUrlFor = Uri Function(LocalTrack track);

/// A playable URI plus the headers its server requires.
typedef ResolvedSource = ({Uri uri, Map<String, String> headers});

/// A playback failure surfaced to the UI.
class PlayerError {
  /// Creates an error for [item].
  const new(this.item, this.error);

  /// The item that failed, if any.
  final QueueItem? item;

  /// The underlying error.
  final Object error;

  /// Human-readable text.
  String get message => switch (error) {
    final BackendException e => e.message,
    final Object e => '$e',
  };

  @override
  String toString() => 'PlayerError(${item?.title}): $message';
}

/// Resolves sources lazily, right before each play.
class SourceResolver {
  /// Creates a resolver.
  const new(this._backend, this._localUrlFor);

  final Backend _backend;
  final LocalUrlFor _localUrlFor;

  /// Resolves [item]; YouTube goes through `extract_audio` every time
  /// because googlevideo URLs expire.
  Future<ResolvedSource> resolve(QueueItem item) async {
    switch (item) {
      case YoutubeItem(:final videoId):
        final info = await _backend.extractAudio(videoId);
        return (uri: Uri.parse(info.url), headers: info.headers);
      case EpisodeItem(:final episode):
        return (
          uri: Uri.parse(episode.audioUrl),
          headers: const <String, String>{},
        );
      case LocalItem(:final track):
        return (uri: _localUrlFor(track), headers: const <String, String>{});
    }
  }
}
