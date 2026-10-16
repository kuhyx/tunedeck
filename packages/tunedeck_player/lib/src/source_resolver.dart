/// Turns a [QueueItem] into something the engine can open.
library;

import 'dart:async';

import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/queue_item.dart';

/// Maps a local file to a playable URI: the file path / content URI on
/// Android, the wrapper's `/media?path=` URL on web.
typedef LocalUrlFor = Uri Function(LocalTrack track);

/// The downloaded copy of a YouTube track / RSS episode, if there is one.
typedef LocalCopyFor = Future<LocalTrack?> Function(QueueItem item);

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

/// A prefetched (possibly still running) extraction and when it started.
typedef _Prefetch = ({Future<StreamInfo> info, DateTime at});

/// Resolves sources right before each play, from a small prefetch cache.
///
/// The handler prefetches the next YouTube item while the current one plays,
/// so the ~20 s `extract_audio` call no longer sits between two tracks.
class SourceResolver {
  /// Creates a resolver; [now] is the clock the [ttl] is measured on;
  /// `localCopyFor` finds downloads to play instead of streaming.
  new(
    this._backend,
    this._localUrlFor, {
    DateTime Function()? now,
    this._localCopyFor,
  }) : _now = now ?? DateTime.now;

  /// googlevideo URLs expire after ~6 h; older prefetches are refetched.
  final Duration ttl = const Duration(hours: 5);

  /// Prefetches kept at once: the next item, plus one superseded by a skip.
  static const int _capacity = 2;

  final Backend _backend;
  final LocalUrlFor _localUrlFor;
  final DateTime Function() _now;
  final LocalCopyFor? _localCopyFor;
  final Map<String, _Prefetch> _cache = {};
  final Map<String, Uri> _resolved = {};

  /// The URI [item] was last resolved to (e2e checks: local file or stream).
  Uri? resolvedUri(QueueItem item) => _resolved[item.id];

  /// Starts extracting [item]'s stream in the background (YouTube only,
  /// and not when a downloaded copy will play instead).
  ///
  /// Never throws: a failed prefetch is dropped and [resolve] extracts anew.
  void prefetch(QueueItem item) {
    if (item is! YoutubeItem || _take(item.videoId, keep: true) != null) {
      return;
    }
    final copies = _localCopyFor;
    if (copies == null) return _extract(item.videoId);
    unawaited(
      copies(item).then<void>(
        (copy) => copy == null ? _extract(item.videoId) : null,
        onError: (Object _) => _extract(item.videoId),
      ),
    );
  }

  void _extract(String id) {
    final entry = (info: _backend.extractAudio(id), at: _now());
    _cache[id] = entry;
    while (_cache.length > _capacity) {
      _cache.remove(_cache.keys.first);
    }
    unawaited(
      entry.info.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_cache[id], entry)) _cache.remove(id);
        },
      ),
    );
  }

  /// A fresh cached extraction for [id]; consumed unless [keep].
  Future<StreamInfo>? _take(String id, {bool keep = false}) {
    final hit = keep ? _cache[id] : _cache.remove(id);
    if (hit == null || _now().difference(hit.at) > ttl) return null;
    return hit.info;
  }

  /// Resolves [item], preferring a downloaded copy (plays offline). A
  /// prefetched YouTube stream is used at most once, so a retry after a
  /// source error (pass [fresh]) always extracts anew.
  Future<ResolvedSource> resolve(QueueItem item, {bool fresh = false}) async {
    final src = await _resolve(item, fresh: fresh);
    _resolved[item.id] = src.uri;
    return src;
  }

  Future<ResolvedSource> _resolve(QueueItem item, {required bool fresh}) async {
    if (item is! LocalItem) {
      if (await _localCopyFor?.call(item) case final LocalTrack copy) {
        return (uri: _localUrlFor(copy), headers: const <String, String>{});
      }
    }
    switch (item) {
      case YoutubeItem(:final videoId):
        final info = await _youtube(videoId, fresh: fresh);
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

  Future<StreamInfo> _youtube(String id, {required bool fresh}) async {
    final cached = _take(id);
    if (!fresh && cached != null) {
      try {
        return await cached;
      } on Object {
        // The prefetch failed after all: extract once more, synchronously.
      }
    }
    return await _backend.extractAudio(id);
  }
}
