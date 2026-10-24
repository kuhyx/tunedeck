/// Background `video_details` fetches for search rows, a few at a time.
library;

import 'dart:async';

import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Detail extractions in flight at once (each is a full yt-dlp run).
const int _detailSlots = 2;

/// A failure that means "stop asking YouTube for now".
final RegExp _rateLimited = RegExp(
  r'\b429\b|not a bot|sign in to confirm',
  caseSensitive: false,
);

/// Asks [fetch] once per id, at most [_detailSlots] at a time; a network or
/// rate-limit failure stops it for good (other failures skip just that row).
class DetailsQueue {
  /// Creates the queue; [onDetails] gets each result until [close].
  new({required this.fetch, required this.onDetails});

  /// Loads one row's details.
  final Future<VideoDetails> Function(String id) fetch;

  /// Receives a loaded row's details.
  final void Function(String id, VideoDetails details) onDetails;

  final _waiting = <String>[];
  final _asked = <String>{};
  var _inFlight = 0;
  var _stopped = false;
  var _closed = false;

  /// Queues [id] unless it was asked for before.
  void want(String id) {
    if (_asked.add(id)) {
      _waiting.add(id);
      _pump();
    }
  }

  /// Stops fetching and drops results still in flight.
  void close() => _closed = true;

  void _pump() {
    while (!_closed &&
        !_stopped &&
        _inFlight < _detailSlots &&
        _waiting.isNotEmpty) {
      _inFlight++;
      unawaited(_fetch(_waiting.removeAt(0)));
    }
  }

  Future<void> _fetch(String id) async {
    try {
      final d = await fetch(id);
      if (!_closed) onDetails(id, d);
    } on BackendException catch (e) {
      // Anything else: this row just stays without details.
      if (e.code == ErrorCode.network || _rateLimited.hasMatch(e.message)) {
        _stopped = true;
      }
    } finally {
      _inFlight--;
      _pump();
    }
  }
}
