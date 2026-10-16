/// Reports a YouTube play to history after enough real listening time.
library;

/// Gaps larger than this between position ticks are seeks, not playback.
const Duration _maxTick = Duration(seconds: 2);

/// Accumulates *played* time (not playhead position) per item and fires
/// [onThreshold] once per play when it crosses [threshold].
class HistoryTracker {
  /// Creates a tracker.
  new(this.onThreshold, {this.threshold = const Duration(seconds: 30)});

  /// Called with the video id once the threshold is reached.
  final void Function(String videoId) onThreshold;

  /// Listening time required before reporting.
  final Duration threshold;

  String? _videoId;
  Duration _played = Duration.zero;
  Duration? _last;
  bool _done = false;

  /// Starts counting for a new play of [videoId] (`null` = not YouTube).
  void start(String? videoId) {
    _videoId = videoId;
    _played = Duration.zero;
    _last = null;
    _done = false;
  }

  /// Feeds one playhead update.
  void onPosition(Duration position, {required bool playing}) {
    final last = _last;
    _last = position;
    final id = _videoId;
    if (id == null || _done || !playing || last == null) return;
    final delta = position - last;
    if (delta <= Duration.zero || delta > _maxTick) return;
    _played += delta;
    if (_played < threshold) return;
    _done = true;
    onThreshold(id);
  }
}
