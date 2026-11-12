import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Wraps [child] in the app's dark theme (showError needs its extension).
Widget wrap(Widget child) => MaterialApp(theme: buildDarkTheme(), home: child);

/// Pumps [child] and lets the first backend futures resolve.
Future<void> pumpScreen(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(wrap(child));
  await tester.pump();
  await tester.pump();
}

const BackendException netError = BackendException(ErrorCode.network, 'boom');

/// What the core answers while Android blocks the app's network.
const BackendException blockedError = BackendException(
  ErrorCode.network,
  'Cannot reach music.youtube.com: [Errno 13] Permission denied',
);

/// Background then foreground, as Android reports it.
void resumeApp(WidgetTester tester) => tester.binding
  ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
  ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
  ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
  ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
  ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
  ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);

/// Leaves the binding in the foreground for the next test.
void keepResumed(WidgetTester tester) => addTearDown(
  () =>
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
);

/// FakeBackend whose jobs walk through [script] one poll at a time, and whose
/// listed methods can be made to fail.
class ScriptedBackend extends FakeBackend {
  ScriptedBackend({
    super.youtubeAvailable,
    super.loggedIn,
    this.script = const [],
    this.failing = const {},
  });

  /// States returned by successive downloadStatus calls (last one repeats).
  List<DownloadJob> script;

  /// Method names that throw [failure].
  Set<String> failing;

  /// What the [failing] methods throw.
  Object failure = netError;

  int statusCalls = 0;
  int startCalls = 0;
  final List<String> refreshed = [];
  final List<LocalTrack> files = [];

  void _maybeFail(String name) {
    if (failing.contains(name)) throw failure;
  }

  DownloadJob _start(String id) {
    startCalls++;
    _maybeFail('downloadStart');
    return DownloadJob(jobId: id, state: JobState.queued, progress: 0);
  }

  @override
  Future<DownloadJob> downloadEpisode(Episode episode) async =>
      _start('job-ep-$startCalls');

  @override
  Future<DownloadJob> downloadTrack(String videoId) async =>
      _start('job-yt-$startCalls');

  @override
  Future<DownloadJob> downloadStatus(String jobId) async {
    _maybeFail('downloadStatus');
    final i = statusCalls++;
    final s = script[i < script.length ? i : script.length - 1];
    return DownloadJob(
      jobId: jobId,
      state: s.state,
      progress: s.progress,
      path: s.path,
      error: s.error,
    );
  }

  @override
  Future<List<LocalTrack>> downloadsList() async {
    _maybeFail('downloadsList');
    return List.of(files);
  }

  /// Path lists of every [deleteLocal] call, in order.
  final List<List<String>> deleteCalls = [];

  @override
  Future<DeleteResult> deleteLocal(List<String> paths) async {
    deleteCalls.add(paths);
    _maybeFail('deleteLocal');
    final gone = [
      for (final f in files)
        if (paths.contains(f.path)) f,
    ];
    files.removeWhere(gone.contains);
    return DeleteResult(
      deleted: gone.length,
      freedBytes: gone.fold(0, (sum, f) => sum + (f.sizeBytes ?? 0)),
    );
  }

  @override
  Future<List<Feed>> rssSubscriptions() async {
    _maybeFail('rssSubscriptions');
    return super.rssSubscriptions();
  }

  @override
  Future<List<Episode>> rssEpisodes(
    String feedUrl, {
    bool refresh = false,
  }) async {
    _maybeFail('rssEpisodes');
    if (refresh) refreshed.add(feedUrl);
    return super.rssEpisodes(feedUrl, refresh: refresh);
  }

  @override
  Future<List<Feed>> rssSearch(String query) async {
    _maybeFail('rssSearch');
    return super.rssSearch(query);
  }

  @override
  Future<Feed> rssSubscribe(String feedUrl) async {
    _maybeFail('rssSubscribe');
    return super.rssSubscribe(feedUrl);
  }

  @override
  Future<void> rssUnsubscribe(String feedUrl) async {
    _maybeFail('rssUnsubscribe');
    return super.rssUnsubscribe(feedUrl);
  }

  @override
  Future<Capabilities> capabilities() async {
    _maybeFail('capabilities');
    return super.capabilities();
  }

  @override
  Future<String?> ytdlpVersion() async {
    _maybeFail('ytdlpVersion');
    // Not via super: FakeBackend reads it from capabilities(), which may be
    // failing on its own.
    return youtubeAvailable ? '2026.10.10.211620' : null;
  }

  @override
  Future<String> ytdlpUpdate() async {
    _maybeFail('ytdlpUpdate');
    return '2026.10.15.000000';
  }

  @override
  Future<AuthStatus> authStatus() async {
    _maybeFail('authStatus');
    return super.authStatus();
  }

  @override
  Future<void> authLogout() async {
    _maybeFail('authLogout');
    return super.authLogout();
  }
}

DownloadJob running(double p) =>
    DownloadJob(jobId: '', state: JobState.running, progress: p);

const DownloadJob doneJob = DownloadJob(
  jobId: '',
  state: JobState.done,
  progress: 1,
  path: '/m/a.m4a',
);

const DownloadJob failedJob = DownloadJob(
  jobId: '',
  state: JobState.failed,
  progress: 0.4,
  error: 'HTTP 403',
);

final Episode ep1 = Episode(
  guid: 'g1',
  feedUrl: 'https://f.example/rss',
  title: 'Pilot',
  audioUrl: 'https://f.example/1.mp3',
  published: DateTime.utc(2026, 10),
);
