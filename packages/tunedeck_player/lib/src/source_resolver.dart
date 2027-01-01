/// Turns a [QueueItem] into something the engine can open.
library;

import 'dart:async';

import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/latency.dart';
import 'package:tunedeck_player/src/queue_item.dart';
import 'package:tunedeck_player/src/stream_prefetcher.dart';

/// Maps a local file to a playable URI: the file path / content URI on
/// Android, the wrapper's `/media?path=` URL on web.
typedef LocalUrlFor = Uri Function(LocalTrack track);

/// The downloaded copy of a YouTube track / RSS episode, if there is one.
typedef LocalCopyFor = Future<LocalTrack?> Function(QueueItem item);

/// Downloads the next track ahead of its turn, if the host wants that. True
/// means it will be a file, so that its stream need not be loaded as well.
typedef DownloadAhead = bool Function(Track track);

/// A playable URI, the headers its server requires, where it came from, and
/// whether its audio is an AI dub (the only track YouTube had), and the
/// untranslated title a stream resolved to (null for files and episodes).
typedef ResolvedSource = ({
  Uri uri,
  Map<String, String> headers,
  SourceLabel label,
  bool aiDub,
  String? title,
});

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

/// Prepares the stream that the queue plays next in the engine.
typedef Preload = void Function(Uri uri, Map<String, String> headers);

/// Resolves sources right before each play, from a small prefetch cache.
///
/// The handler prefetches the next YouTube item while the current one plays,
/// and [hint] warms the rows on screen (fast path only), so a tap rarely
/// waits for an extraction. See [StreamPrefetcher] for the rate-limit budget.
class SourceResolver {
  /// Creates a resolver; [now] is the clock the TTL is measured on;
  /// `localCopyFor` finds downloads to play instead of streaming, and
  /// `downloadAhead` makes one of the next track.
  new(
    this._backend,
    this._localUrlFor, {
    DateTime Function()? now,
    this._localCopyFor,
    this._downloadAhead,
    Duration debounce = const Duration(milliseconds: 250),
    Preload? preload,
  }) {
    _prefetcher = StreamPrefetcher(
      _backend,
      (track) async => await _localCopyFor?.call(YoutubeItem(track)) != null,
      now: now,
      debounce: debounce,
      // The next track is also prepared in the engine, paused. A row that is
      // only on screen is not: on the phone its tap was no faster for it (0.5 s
      // either way), and each row cost a song's worth of mobile data.
      onReady: (info, {required hint}) {
        if (info.live || hint) return;
        if (_next case final next? when _fetchAhead(next)) return;
        preload?.call(Uri.parse(info.url), info.headers);
      },
    );
  }

  /// How long an extraction stays usable.
  Duration get ttl => _prefetcher.ttl;

  final Backend _backend;
  final LocalUrlFor _localUrlFor;
  final LocalCopyFor? _localCopyFor;
  final DownloadAhead? _downloadAhead;
  Track? _next;
  String? _ahead;
  late final StreamPrefetcher _prefetcher;
  final Map<String, Uri> _resolved = {};

  /// The URI [item] was last resolved to (e2e checks: local file or stream).
  Uri? resolvedUri(QueueItem item) => _resolved[item.id];

  /// Starts extracting [item]'s stream in the background (YouTube only,
  /// and not when a downloaded copy will play instead).
  ///
  /// Never throws: a failed prefetch is dropped and [resolve] extracts anew.
  void prefetch(QueueItem item) {
    if (item is! YoutubeItem) return;
    final YoutubeItem(videoId: id, :track) = item;
    _next = track;
    // Its row was on screen, so the stream is known: only the file is missing.
    if (_prefetcher.has(id)) {
      _fetchAhead(track);
      return;
    }
    final copies = _localCopyFor;
    if (copies == null) return _prefetcher.request(id);
    unawaited(
      copies(item).then<void>(
        (copy) => copy == null ? _prefetcher.request(id) : null,
        onError: (Object _) => _prefetcher.request(id),
      ),
    );
  }

  // Once per next track: a queue edit asks again, a failed download does not.
  bool _fetchAhead(Track track) {
    if (track.videoId == _ahead) return true;
    if (!(_downloadAhead?.call(track) ?? false)) return false;
    _ahead = track.videoId;
    return true;
  }

  /// A track row was shown: its stream may be warmed (fast path only, a few
  /// rows at a time, never while YouTube is pushing back).
  void hint(Track track) => _prefetcher.hint(track);

  /// Resolves [item], preferring a downloaded copy (plays offline). A
  /// prefetched YouTube stream is used at most once, so a retry after a
  /// source error (pass [fresh]) always extracts anew, with yt-dlp.
  Future<ResolvedSource> resolve(QueueItem item, {bool fresh = false}) async {
    final src = await _resolve(item, fresh: fresh);
    _resolved[item.id] = src.uri;
    return src;
  }

  static const Map<String, String> _noHeaders = {};

  Future<ResolvedSource> _resolve(QueueItem item, {required bool fresh}) async {
    if (item is! LocalItem) {
      if (await _localCopyFor?.call(item) case final LocalTrack copy) {
        return (
          uri: _localUrlFor(copy),
          headers: _noHeaders,
          label: (source: 'local', origin: null),
          aiDub: copy.aiDub,
          title: null,
        );
      }
    }
    switch (item) {
      case YoutubeItem(:final videoId):
        return await _youtube(videoId, fresh: fresh);
      case EpisodeItem(:final episode):
        return (
          uri: Uri.parse(episode.audioUrl),
          headers: _noHeaders,
          label: (source: 'episode', origin: null),
          aiDub: false,
          title: null,
        );
      case LocalItem(:final track):
        return (
          uri: _localUrlFor(track),
          headers: _noHeaders,
          label: (source: 'local', origin: null),
          aiDub: track.aiDub,
          title: null,
        );
    }
  }

  Future<ResolvedSource> _youtube(String id, {required bool fresh}) async {
    if (fresh) _prefetcher.discard(id);
    final cached = fresh ? null : _prefetcher.take(id);
    if (cached != null) {
      try {
        return _stream(await cached, prefetched: true);
      } on Object {
        // The prefetch failed after all: extract once more, synchronously.
      }
    }
    try {
      final mode = fresh ? ExtractMode.ytdlp : ExtractMode.auto;
      return _stream(await _backend.extractAudio(id, mode: mode));
    } on Object catch (e) {
      _prefetcher.noteFailure(e);
      rethrow;
    }
  }

  ResolvedSource _stream(StreamInfo info, {bool prefetched = false}) => (
    uri: Uri.parse(info.url),
    headers: info.headers,
    label: (
      source: prefetched ? 'prefetched' : info.source ?? 'ytdlp',
      origin: prefetched ? info.source : null,
    ),
    aiDub: info.aiDub,
    title: info.title,
  );

  /// Stops the pending hint timer.
  void dispose() => _prefetcher.dispose();
}
