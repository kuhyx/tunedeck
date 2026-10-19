/// Tracks the downloads this session started by polling the backend.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Schedules one poll; injectable so tests can drive the clock.
typedef PollTimer = Timer Function(Duration delay, void Function() callback);

/// Identity of a YouTube download (one job per item at a time).
String trackKey(String videoId) => 'yt:$videoId';

/// Identity of an RSS episode download.
String episodeKey(String guid) => 'rss:$guid';

/// One download the user started, with what is needed to retry it.
class DownloadEntry {
  new _(this.key, this.title, this._start, this.job);

  /// [trackKey] / [episodeKey] of what is downloaded.
  final String key;

  /// Display title (episode title, or the track title / video id).
  final String title;

  final Future<DownloadJob> Function() _start;

  /// Latest snapshot from the backend.
  DownloadJob job;

  /// True while the job is queued or running.
  bool get isActive =>
      job.state == JobState.queued || job.state == JobState.running;
}

/// Starts downloads and polls `download_status` every [interval] until each
/// job is done or failed.
///
/// One timer at a time: the next poll is scheduled only after the previous
/// round returned, so a slow host never gets overlapping status calls.
class DownloadsController extends ChangeNotifier {
  /// Creates a controller over [backend].
  new(
    this.backend, {
    this.interval = const Duration(seconds: 1),
    PollTimer? timer,
  }) : _timer = timer ?? Timer.new;

  /// The host core.
  final Backend backend;

  /// Delay between polls.
  final Duration interval;

  final PollTimer _timer;
  final List<DownloadEntry> _jobs = [];
  final _aiDubs = StreamController<LocalTrack>.broadcast();
  Timer? _pending;
  bool _disposed = false;

  /// Number of jobs that reached `done`; listeners reload the file list
  /// when it changes.
  int finished = 0;

  /// Finished YouTube downloads saved with only an AI-dubbed track (their
  /// `ai_dub`; the title is the core's untranslated one). Each finished job
  /// is checked once.
  Stream<LocalTrack> get aiDubs => _aiDubs.stream;

  /// Every tracked job, oldest first.
  List<DownloadEntry> get jobs => List.unmodifiable(_jobs);

  /// Jobs still queued or running.
  List<DownloadEntry> get active => [
    for (final e in _jobs)
      if (e.isActive) e,
  ];

  /// Downloads an RSS episode; completes with its entry once started (or
  /// failed to start).
  Future<DownloadEntry> startEpisode(Episode episode) => _add(
    episodeKey(episode.guid),
    episode.title,
    () => backend.downloadEpisode(episode),
  );

  /// Downloads a YouTube track; [title] defaults to the video id. Completes
  /// with its entry once started (or failed to start).
  Future<DownloadEntry> startTrack(String videoId, {String? title}) => _add(
    trackKey(videoId),
    title ?? videoId,
    () => backend.downloadTrack(videoId),
  );

  /// Whether a job for [key] is queued or running.
  bool isActive(String key) => active.any((e) => e.key == key);

  /// Starts a failed entry again, in place.
  Future<void> retry(DownloadEntry entry) => _run(entry);

  /// Forgets an entry (typically a failed one).
  void dismiss(DownloadEntry entry) {
    _jobs.remove(entry);
    notifyListeners();
  }

  /// A second start while a job for the same item runs returns that job.
  Future<DownloadEntry> _add(
    String key,
    String title,
    Future<DownloadJob> Function() start,
  ) async {
    for (final e in active) {
      if (e.key == key) return e;
    }
    final entry = DownloadEntry._(
      key,
      title,
      start,
      const DownloadJob(jobId: '', state: JobState.queued, progress: 0),
    );
    _jobs.add(entry);
    await _run(entry);
    return entry;
  }

  Future<void> _run(DownloadEntry entry) async {
    _update(entry, await _guard(entry, entry._start));
    _schedule();
  }

  void _schedule() {
    if (_disposed || _pending != null || active.isEmpty) return;
    _pending = _timer(interval, () => unawaited(_poll()));
  }

  Future<void> _poll() async {
    final round = active;
    final snapshots = await Future.wait([
      for (final e in round)
        _guard(e, () => backend.downloadStatus(e.job.jobId)),
    ]);
    _pending = null;
    if (_disposed) return;
    for (var i = 0; i < round.length; i++) {
      _update(round[i], snapshots[i]);
    }
    _schedule();
  }

  Future<DownloadJob> _guard(
    DownloadEntry e,
    Future<DownloadJob> Function() call,
  ) async {
    try {
      return await call();
    } on Object catch (err) {
      return DownloadJob(
        jobId: e.job.jobId,
        state: JobState.failed,
        progress: e.job.progress,
        error: err is BackendException ? err.message : '$err',
      );
    }
  }

  void _update(DownloadEntry e, DownloadJob job) {
    if (_disposed) return;
    final wasDone = e.job.state == JobState.done;
    e.job = job;
    if (job.state == JobState.done && !wasDone) {
      finished++;
      if (e.key.startsWith('yt:')) unawaited(_checkDub(e, job.path));
    }
    notifyListeners();
  }

  /// `DownloadJob` carries no `ai_dub`: the finished file's LocalTrack does.
  Future<void> _checkDub(DownloadEntry e, String? path) async {
    final videoId = e.key.substring('yt:'.length);
    try {
      for (final f in await backend.downloadsList()) {
        final mine = f.path == path || f.videoId == videoId;
        if (mine && f.aiDub && !_disposed) return _aiDubs.add(f);
      }
    } on Object {
      // Unlisted for now: the Downloads badge still shows it later.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pending?.cancel();
    unawaited(_aiDubs.close());
    super.dispose();
  }
}
