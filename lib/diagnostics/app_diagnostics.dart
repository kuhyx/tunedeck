/// Android diagnostics: the rolling log file, platform probes, the error
/// report outbox and the automatic upload to the dufs server.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:tunedeck/diagnostics/diagnostics_channel.dart';
import 'package:tunedeck/diagnostics/log_file.dart';
import 'package:tunedeck/diagnostics/outbox.dart';
import 'package:tunedeck/diagnostics/upload_paths.dart';
import 'package:tunedeck/diagnostics/upload_service.dart';
import 'package:tunedeck_backend/diagnostics.dart';

/// Logcat lines fetched for an error report.
const int logcatLines = 2000;

/// Logcat lines that go into a normal (hourly / on-pause) log upload.
const int logLogcatLines = 500;

/// [MemoryDiagnostics] plus disk, Kotlin probes and upload. Uploads never
/// throw and never block the caller: every failure becomes an
/// [UploadStatus] and a log line.
class AppDiagnostics extends MemoryDiagnostics {
  new _({
    required this.platform,
    required this.deviceId,
    required this.outbox,
    required this._file,
    required http.Client client,
    required this._info,
    required DateTime Function() clock,
  }) : super(clock: clock) {
    uploads = UploadService(
      platform: platform,
      outbox: outbox,
      secrets: secrets,
      client: client,
      clock: clock,
      onFailure: (m) => log(m, where: 'upload', level: LogLevel.warn),
    );
  }

  /// Opens the diagnostics dir under the app's files dir (from Kotlin).
  static Future<AppDiagnostics> open({
    DiagnosticsPlatform platform = const DiagnosticsChannel(),
    http.Client? client,
    DateTime Function()? clock,
  }) async {
    final info = await platform.info();
    final root = Directory('${info['files_dir']! as String}/diagnostics');
    final now = clock ?? DateTime.now;
    final d = AppDiagnostics._(
      platform: platform,
      deviceId: await _deviceId(root),
      outbox: Outbox(Directory('${root.path}/outbox'), clock: now),
      file: LogFile(Directory('${root.path}/logs'), clock: now),
      client: client ?? http.Client(),
      info: info,
      clock: now,
    );
    await d.uploads.load();
    return d;
  }

  static Future<String> _deviceId(Directory root) async {
    final f = File('${root.path}/device_id');
    if (f.existsSync()) {
      final id = (await f.readAsString()).trim();
      if (RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) return id;
    }
    final rnd = Random.secure();
    final id = [for (var i = 0; i < 16; i++) rnd.nextInt(256).toRadixString(16)]
        .map((h) => h.padLeft(2, '0'))
        .join();
    await root.create(recursive: true);
    await f.writeAsString(id);
    return id;
  }

  /// The Kotlin side.
  final DiagnosticsPlatform platform;

  /// Persisted per-install id (random hex, generated once).
  final String deviceId;

  /// Error reports waiting for upload.
  final Outbox outbox;

  /// Credential, uploads and their status.
  late final UploadService uploads;

  final LogFile _file;
  final Map<String, Object?> _info;
  final Set<Future<void>> _inflight = {};
  final List<Timer> _timers = [];
  AppLifecycleListener? _lifecycle;
  int _logCursor = 0;
  Future<UploadStatus?>? _logUpload;

  // Background work the tests can await (idle); errors are already logged.
  void _track(Future<void> f) {
    final g = f.catchError((Object _) {});
    _inflight.add(g);
    unawaited(g.whenComplete(() => _inflight.remove(g)));
  }

  @override
  Future<void> idle() async {
    await super.idle();
    while (_inflight.isNotEmpty) {
      await Future.wait(_inflight.toList());
    }
  }

  @override
  void onLine(LogLine line) => _file.append(line.format());

  @override
  Future<Map<String, Object?>> snapshot() => platform.snapshot();

  @override
  Future<List<String>> logcat() => platform.logcat(logcatLines);

  @override
  Future<AppInfo> appInfo() async {
    final i = _info;
    return AppInfo(
      version: '${i['version_name'] ?? '?'}+${i['version_code'] ?? '?'}',
      gitSha: dartDefineGitSha != 'unknown'
          ? dartDefineGitSha
          : '${i['git_sha'] ?? 'unknown'}',
      device:
          '${i['manufacturer']} ${i['model']}, '
          'Android ${i['release']} (SDK ${i['sdk_int']})',
    );
  }

  @override
  Future<void> onReport(Report report) async {
    final sig = report.signature;
    if (sig == null) return;
    final info = await appInfo();
    final queued = await outbox.enqueue(
      errorReportName(deviceId, report.created, sig),
      sig,
      errorReportFile(
        signature: sig,
        created: report.created,
        appVersion: info.version,
        gitSha: info.gitSha,
        deviceId: deviceId,
        report: report.text,
      ),
    );
    if (queued) _track(flushOutbox());
  }

  /// Uploads every queued error report (no credential: does nothing).
  Future<void> flushOutbox() => uploads.flushOutbox();

  /// Uploads the Dart log lines since the previous upload plus the logcat
  /// tail. Skipped without a credential or when nothing new was logged,
  /// unless [note] (a test upload) is given.
  Future<UploadStatus?> uploadLogs({String? note}) =>
      _logUpload ??= _uploadLogs(note).whenComplete(() => _logUpload = null);

  Future<UploadStatus?> _uploadLogs(String? note) async {
    final lines = ring.since(_logCursor);
    if (note == null && (uploads.usable == null || lines.isEmpty)) {
      return null;
    }
    final upto = ring.lastSeq;
    List<String> cat;
    try {
      cat = await logcat().timeout(probeTimeout);
    } on Object catch (e) {
      cat = ['logcat failed: $e'];
    }
    // Hourly uploads keep the newest lines only; reports carry more.
    if (cat.length > logLogcatLines) {
      cat = cat.sublist(cat.length - logLogcatLines);
    }
    final body = [
      ?note,
      for (final l in lines) l.format(),
      '',
      '--- logcat (own process) ---',
      ...cat,
    ].join('\n');
    final s = await uploads.put(
      logPath(deviceId, now()),
      redact(body, secrets: secrets),
    );
    if (s.ok) _logCursor = upto;
    return s;
  }

  @override
  UploadStatus? get lastUpload => uploads.last;

  @override
  Stream<UploadStatus> get uploadStatus => uploads.statuses;

  @override
  Future<UploadConfig> uploadConfig() async => uploads.config();

  @override
  Future<void> saveUploadConfig(UploadConfig config, {String? password}) async {
    await uploads.save(config, password: password);
    _track(flushOutbox());
  }

  @override
  Future<UploadStatus> testUpload() async {
    final note = 'test upload from Settings at ${isoSeconds(now())}';
    final s = (await uploadLogs(note: note))!;
    _track(flushOutbox());
    return s;
  }

  /// Retries the outbox every 15 min and on resume; uploads logs hourly and
  /// when the app goes to the background. Call once, after the binding.
  void startBackground() {
    void flush() => _track(flushOutbox());
    void logs() => _track(uploadLogs());
    _timers
      ..add(Timer.periodic(const Duration(minutes: 15), (_) => flush()))
      ..add(Timer.periodic(const Duration(hours: 1), (_) => logs()));
    _lifecycle = AppLifecycleListener(onResume: flush, onPause: logs);
    flush();
  }

  /// Stops the timers and the lifecycle listener (tests).
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _lifecycle?.dispose();
    unawaited(uploads.close());
  }
}
