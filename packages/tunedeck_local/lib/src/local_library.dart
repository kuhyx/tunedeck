/// Which YouTube tracks / RSS episodes already have a downloaded copy.
library;

import 'dart:async';

import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_covers/tunedeck_covers.dart';
import 'package:tunedeck_local/src/downloads_controller.dart';

/// Index of `downloads_list` by `video_id` and `guid`, reloaded whenever a
/// download finishes. Local only (no network), so it works offline. Also
/// tells [localCovers] which videos have a file.
class LocalLibrary {
  /// Loads now and follows [downloads].
  new(this.backend, this.downloads) : _seen = downloads.finished {
    downloads.addListener(_changed);
    _ready = refresh();
  }

  /// The host core.
  final Backend backend;

  /// The root downloads controller.
  final DownloadsController downloads;

  int _seen;
  late Future<void> _ready;
  bool _loaded = false;
  Map<String, LocalTrack> _byVideo = const {};
  Map<String, LocalTrack> _byGuid = const {};

  void _changed() {
    if (downloads.finished == _seen) return;
    _seen = downloads.finished;
    _ready = refresh();
  }

  /// Re-reads the list; a failure leaves an empty index (stream instead).
  Future<void> refresh() async {
    List<LocalTrack> files;
    try {
      files = await backend.downloadsList();
    } on Object {
      files = const [];
    }
    _byVideo = {
      for (final f in files)
        if (f.videoId case final String id) id: f,
    };
    _byGuid = {
      for (final f in files)
        if (f.guid case final String g) g: f,
    };
    localCovers.value = {
      for (final MapEntry(:key, :value) in _byVideo.entries) key: value.path,
    };
    _loaded = true;
  }

  /// Whether a download of [videoId] is on disk (as of the last load).
  bool hasVideo(String videoId) => _byVideo.containsKey(videoId);

  /// Whether a download of episode [guid] is on disk.
  bool hasEpisode(String guid) => _byGuid.containsKey(guid);

  /// The local copy of a video or episode. Waits for the very first load
  /// only; a reload after a finished download (a tree walk in the core,
  /// seconds under load) never delays a lookup, which answers from the
  /// previous index, so tapping a downloaded track starts at once.
  Future<LocalTrack?> copyFor({String? videoId, String? guid}) async {
    if (!_loaded) await _ready;
    return _byVideo[videoId] ?? _byGuid[guid];
  }

  /// Stops following the downloads controller.
  void dispose() => downloads.removeListener(_changed);
}
