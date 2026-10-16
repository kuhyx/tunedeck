/// Settings + SponsorBlock half of [FakeBackend] (250-line cap).
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/sponsor_models.dart';

/// In-memory settings and per-video segments.
mixin FakePrefs implements Backend {
  /// Mirrors `capabilities.youtube_available`.
  bool get youtubeAvailable;

  AppSettings _settings = AppSettings.defaults;

  /// Segments returned by [sponsorSegments], by video id (default none).
  final Map<String, List<SponsorSegment>> segments = {};

  /// When set, [sponsorSegments] throws it (e.g. a `network` failure).
  BackendException? sponsorError;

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
  }) async => _settings = _settings.copyWith(
    autoDownload: autoDownload,
    sponsorblock: sponsorblock,
    categories: categories,
  );
}
