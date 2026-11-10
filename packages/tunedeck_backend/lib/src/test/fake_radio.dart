/// Radio half of `FakeBackend`, split out to respect the 250-line cap.
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/music_models.dart';

/// `radio` with canned pages per seed and a call log, for other packages'
/// tests; unknown seeds get every seed track except the seed itself.
mixin FakeRadio implements Backend {
  /// The seed catalogue.
  List<Track> get tracks;

  /// Whether YouTube calls succeed.
  bool get youtubeAvailable;

  /// Canned answers keyed by the `videoId` asked for.
  final Map<String, RadioPage> radioPages = {};

  /// Every `radio` call as (videoId, playlistId), in order.
  final List<(String, String?)> radioCalls = [];

  /// When set, `radio` throws it (the call is still recorded).
  BackendException? radioError;

  @override
  Future<RadioPage> radio(String videoId, {String? playlistId}) async {
    radioCalls.add((videoId, playlistId));
    if (!youtubeAvailable) {
      throw const BackendException(ErrorCode.youtubeUnavailable, 'fake');
    }
    if (radioError case final error?) throw error;
    return radioPages[videoId] ??
        RadioPage(
          playlistId: playlistId ?? 'RDAMVM$videoId',
          tracks: [
            for (final t in tracks)
              if (t.videoId != videoId) t,
          ],
        );
  }
}
