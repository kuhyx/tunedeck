/// [Diagnostics] with the in-memory log and full report building; hosts
/// extend it with disk, platform probes and upload (the web build uses it
/// as-is).
library;

import 'package:tunedeck_backend/src/diag/diagnostics.dart';
import 'package:tunedeck_backend/src/diag/error_signature.dart';
import 'package:tunedeck_backend/src/diag/log_ring.dart';
import 'package:tunedeck_backend/src/diag/redact.dart';
import 'package:tunedeck_backend/src/diag/report_builder.dart';

/// Build-time git sha (`--dart-define=TUNEDECK_GIT_SHA=...`); Android
/// reads the one Gradle bakes in instead.
const String dartDefineGitSha = String.fromEnvironment(
  'TUNEDECK_GIT_SHA',
  defaultValue: 'unknown',
);

/// What the host knows about the build and the device.
class AppInfo {
  /// Creates the info.
  const new({
    this.version = 'unknown',
    this.gitSha = dartDefineGitSha,
    this.device = 'unknown',
  });

  /// `versionName+versionCode`.
  final String version;

  /// Short git sha of the build.
  final String gitSha;

  /// "Google Pixel 6a, Android 16 (SDK 36)".
  final String device;
}

/// In-memory diagnostics; subclasses override the hooks below.
class MemoryDiagnostics extends NoopDiagnostics {
  /// Creates it; [clock] and [ring] are injectable for tests.
  new({
    LogRing? ring,
    DateTime Function()? clock,
    this.probeTimeout = const Duration(seconds: 3),
  }) : ring = ring ?? LogRing(),
       _clock = clock ?? DateTime.now;

  /// The newest log lines.
  final LogRing ring;

  /// How long a report waits for each probe (snapshot, logcat, yt-dlp).
  final Duration probeTimeout;

  /// Literals redacted from every line and report (the upload password).
  final Set<String> secrets = {};

  /// Asks the core for the yt-dlp version; set once the backend exists.
  Future<String?> Function()? ytdlpVersion;

  final DateTime Function() _clock;

  /// The current time (the injected clock).
  DateTime now() => _clock();

  @override
  void log(
    String message, {
    String where = 'app',
    LogLevel level = LogLevel.info,
  }) {
    final line = ring.add(
      level,
      where,
      redact(message, secrets: secrets),
      now(),
    );
    try {
      onLine(line);
    } on Object {
      // Persisting a line must never fail the caller.
    }
  }

  @override
  void reportError(Object error, StackTrace? stack, {String where = 'app'}) {
    try {
      log('$error', where: where, level: LogLevel.error);
      // A burst of one error (every frame, every retry) builds one report;
      // the outbox's own 1 h dedupe catches the rest.
      final sig = errorSignature(error, stack);
      final last = _lastReport[sig];
      final t = now();
      if (last != null && t.difference(last) < reportBurst) return;
      _lastReport[sig] = t;
      // One at a time, so the outbox sees duplicates in order.
      _reports = _reports.then((_) => _report(error, stack, where));
    } on Object {
      // An error whose toString throws must not take the reporter down.
    }
  }

  /// Same-signature reports closer together than this are skipped.
  static const Duration reportBurst = Duration(minutes: 1);

  final Map<String, DateTime> _lastReport = {};
  Future<void> _reports = Future.value();

  /// Completes once every report queued so far has been handed on.
  Future<void> idle() => _reports;

  Future<void> _report(Object error, StackTrace? stack, String where) async {
    try {
      await onReport(await report(error: error, stack: stack, where: where));
    } on Object catch (e) {
      // Logged, never re-reported: no report loop.
      log('report failed: $e', where: 'diagnostics', level: LogLevel.warn);
    }
  }

  /// Collects the host's probes and builds the report.
  Future<Report> report({
    Object? error,
    StackTrace? stack,
    String where = 'app',
  }) async {
    final (snap, cat, info, ytdlp) = await (
      _probe(snapshot, (e) => {'snapshot failed': '$e'}),
      _probe(logcat, (e) => ['logcat failed: $e']),
      _probe(appInfo, (_) => const AppInfo()),
      _probe(ytdlpVersion ?? () async => null, (_) => null),
    ).wait;
    return composeReport(
      ReportInput(
        created: now(),
        error: error,
        stack: stack,
        where: where,
        appVersion: info.version,
        gitSha: info.gitSha,
        ytdlpVersion: ytdlp,
        device: info.device,
        snapshot: snap,
        dartLog: ring.tail(reportLogLines),
        logcat: cat,
        secrets: secrets.toList(),
      ),
    );
  }

  Future<T> _probe<T>(
    Future<T> Function() probe,
    T Function(Object error) fallback,
  ) async {
    try {
      return await probe().timeout(probeTimeout);
    } on Object catch (e) {
      return fallback(e);
    }
  }

  @override
  Future<String> buildReport({
    Object? error,
    StackTrace? stack,
    String where = 'app',
  }) async => (await report(error: error, stack: stack, where: where)).text;

  /// Called with every new (redacted) line; hosts persist it.
  void onLine(LogLine line) {}

  /// Called with every report [reportError] built; hosts queue the upload.
  Future<void> onReport(Report report) async {}

  /// Network / power state for the report.
  Future<Map<String, Object?>> snapshot() async => const {};

  /// Own-process logcat lines, oldest first.
  Future<List<String>> logcat() async => const [];

  /// Build and device facts.
  Future<AppInfo> appInfo() async => const AppInfo();
}
