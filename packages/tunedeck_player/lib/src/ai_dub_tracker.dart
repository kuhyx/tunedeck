/// Which queue items play an AI-dubbed audio track, announced once per start.
library;

import 'dart:async';

import 'package:tunedeck_player/src/queue_item.dart';
import 'package:tunedeck_player/src/source_resolver.dart';

/// Remembers the items whose resolved audio was an AI dub (the core's
/// `ai_dub: true`: YouTube offered nothing else) and announces a dubbed
/// *stream* once per playback start. A retry of the same start (expired URL,
/// rejected source) does not announce it again; a played download only gets
/// the badge, it was announced when it finished downloading.
class AiDubTracker {
  final Set<String> _ids = {};
  final _events = StreamController<QueueItem>.broadcast();
  bool _announced = false;

  /// Items that just started streaming an AI dub.
  Stream<QueueItem> get events => _events.stream;

  /// Whether [item] plays (or last played) an AI-dubbed track.
  bool isAiDub(QueueItem item) =>
      _ids.contains(item.id) || (item is LocalItem && item.track.aiDub);

  /// A new playback start (not a retry of the current one).
  void start() => _announced = false;

  /// [item] opened from [src].
  void opened(QueueItem item, ResolvedSource src) {
    if (!src.aiDub) {
      _ids.remove(item.id);
      return;
    }
    _ids.add(item.id);
    if (_announced || src.label.source == 'local') return;
    _announced = true;
    _events.add(item);
  }

  /// Closes [events].
  Future<void> close() => _events.close();
}
