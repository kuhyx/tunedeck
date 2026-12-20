/// Settings, SponsorBlock and queue-store part of [FakeBackend] (line cap).
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/local_models.dart';
import 'package:tunedeck_backend/src/music_models.dart';
import 'package:tunedeck_backend/src/sponsor_models.dart';

/// In-memory settings, per-video segments and the saved queue snapshot.
mixin FakePrefs implements Backend {
  /// Mirrors `capabilities.youtube_available`.
  bool get youtubeAvailable;

  AppSettings _settings = AppSettings.defaults;

  /// Segments returned by [sponsorSegments], by video id (default none).
  final Map<String, List<SponsorSegment>> segments = {};

  /// When set, [sponsorSegments] throws it (e.g. a `network` failure).
  BackendException? sponsorError;

  /// What [auditDownloads] answers.
  AuditResult auditResult = AuditResult.none;

  /// When set, [auditDownloads] throws it (e.g. an old core's bad_params).
  BackendException? auditError;

  /// When set, [auditDownloads] waits for it first.
  Future<void>? auditGate;

  /// What [loadQueue] answers; [saveQueue] replaces it.
  Json? savedQueue;

  /// Number of successful [saveQueue] calls.
  int queueSaves = 0;

  /// When set, [loadQueue] and [saveQueue] throw it.
  BackendException? queueError;

  /// What [loadDownloadsView] answers; [saveDownloadsView] replaces it.
  Json? savedView;

  /// Number of [saveDownloadsView] calls.
  int viewSaves = 0;

  /// Number of [auditDownloads] calls.
  int audits = 0;

  /// The `once` flag of each [auditDownloads] call, in order.
  final List<bool> auditModes = [];

  @override
  Future<AuditResult> auditDownloads({bool once = false}) async {
    audits++;
    auditModes.add(once);
    await auditGate;
    if (auditError case final BackendException e) throw e;
    return auditResult;
  }

  @override
  Future<List<SponsorSegment>> sponsorSegments(String videoId) async {
    if (!youtubeAvailable) {
      throw const BackendException(ErrorCode.youtubeUnavailable, 'fake');
    }
    if (sponsorError case final BackendException e) throw e;
    return segments[videoId] ?? const [];
  }

  @override
  Future<AppSettings> settings() async => _settings;

  @override
  Future<AppSettings> updateSettings({
    bool? autoDownload,
    bool? sponsorblock,
    Map<SponsorCategory, bool>? categories,
    String? encoderUrl,
    String? encoderToken,
  }) async => _settings = _settings.copyWith(
    autoDownload: autoDownload,
    sponsorblock: sponsorblock,
    categories: categories,
    encoderUrl: encoderUrl,
    encoderToken: encoderToken,
  );

  @override
  Future<Json?> loadQueue() async {
    if (queueError case final BackendException e) throw e;
    return savedQueue;
  }

  @override
  Future<void> saveQueue(Json snapshot) async {
    if (queueError case final BackendException e) throw e;
    savedQueue = snapshot;
    queueSaves++;
  }

  @override
  Future<Json?> loadDownloadsView() async => savedView;

  @override
  Future<void> saveDownloadsView(Json view) async {
    savedView = view;
    viewSaves++;
  }

  /// Resume points by key ([savePosition] with `null` removes one).
  final Map<String, Duration> positions = {};

  /// Every key [loadPosition] was asked for, in order.
  final List<String> positionLookups = [];

  /// When set, [loadPosition] and [savePosition] throw it.
  BackendException? positionError;

  @override
  Future<Duration?> loadPosition(String key) async {
    positionLookups.add(key);
    if (positionError case final BackendException e) throw e;
    return positions[key];
  }

  @override
  Future<void> savePosition(String key, Duration? position) async {
    if (positionError case final BackendException e) throw e;
    if (position == null) {
      positions.remove(key);
    } else {
      positions[key] = position;
    }
  }
}
