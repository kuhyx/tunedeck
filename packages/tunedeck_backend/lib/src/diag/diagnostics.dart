/// The app-wide diagnostics hook: library widgets report errors and build
/// "copy for Claude" reports through [Diagnostics.instance]; the app
/// installs the real implementation at start-up.
library;

import 'package:tunedeck_backend/src/diag/log_ring.dart';
import 'package:tunedeck_backend/src/diag/report_builder.dart';

/// Default WebDAV (dufs) server for log uploads.
const String defaultUploadUrl = 'https://kuhy-cloud.duckdns.org';

/// Default upload login (scoped to `/tunedeck-logs` on the server).
const String defaultUploadUser = 'tunedeck';

/// Where uploads go; the password itself never leaves the platform vault.
class UploadConfig {
  /// Creates a config.
  const new({
    this.url = defaultUploadUrl,
    this.user = defaultUploadUser,
    this.hasPassword = false,
  });

  /// Server base URL (`/tunedeck-logs/...` is appended).
  final String url;

  /// Basic-auth user.
  final String user;

  /// Whether a password is stored (uploads run only then).
  final bool hasPassword;
}

/// [UploadStatus.message] when this device has no upload at all (no-op
/// diagnostics): a "prohibited" sign instead of a sentence (textgate).
const String uploadUnavailableMark = '⊘';

/// Outcome of the most recent upload attempt.
class UploadStatus {
  /// Creates a status.
  const new({required this.time, required this.ok, required this.message});

  /// When it finished.
  final DateTime time;

  /// Whether the server answered 2xx.
  final bool ok;

  /// What happened ("uploaded errors/x.md", "HTTP 401", "no credential").
  final String message;
}

/// Error capture, report building and log upload.
abstract interface class Diagnostics {
  /// The installed implementation; a no-op until the app installs one.
  static Diagnostics instance = const NoopDiagnostics();

  /// Appends one line to the app log (redacted first).
  void log(
    String message, {
    String where = 'app',
    LogLevel level = LogLevel.info,
  });

  /// Records a failure: logs it and queues an error report for upload.
  /// Never throws.
  void reportError(Object error, StackTrace? stack, {String where = 'app'});

  /// The copy-to-prompt markdown for [error] (or a plain diagnostics
  /// snapshot without one).
  Future<String> buildReport({
    Object? error,
    StackTrace? stack,
    String where = 'app',
  });

  /// The stored upload settings.
  Future<UploadConfig> uploadConfig();

  /// Stores [config]; a non-null [password] replaces the stored one (empty
  /// clears it, which turns uploads off).
  Future<void> saveUploadConfig(UploadConfig config, {String? password});

  /// Uploads a small log now and reports how it went.
  Future<UploadStatus> testUpload();

  /// The latest upload outcome, null before the first attempt.
  UploadStatus? get lastUpload;

  /// Every upload outcome as it happens.
  Stream<UploadStatus> get uploadStatus;
}

/// Does nothing except build a minimal report (tests, before start-up).
class NoopDiagnostics implements Diagnostics {
  /// Creates the no-op.
  const new();

  @override
  void log(
    String message, {
    String where = 'app',
    LogLevel level = LogLevel.info,
  }) {}

  @override
  void reportError(Object error, StackTrace? stack, {String where = 'app'}) {}

  @override
  Future<String> buildReport({
    Object? error,
    StackTrace? stack,
    String where = 'app',
  }) async => composeReport(
    ReportInput(
      created: DateTime.now(),
      error: error,
      stack: stack,
      where: where,
    ),
  ).text;

  @override
  Future<UploadConfig> uploadConfig() async => const UploadConfig();

  @override
  Future<void> saveUploadConfig(
    UploadConfig config, {
    String? password,
  }) async {}

  @override
  Future<UploadStatus> testUpload() async => UploadStatus(
    time: DateTime.now(),
    ok: false,
    // textgate: a symbol, not a sentence; `ok: false` carries the meaning.
    message: uploadUnavailableMark,
  );

  @override
  UploadStatus? get lastUpload => null;

  @override
  Stream<UploadStatus> get uploadStatus => const Stream.empty();
}
