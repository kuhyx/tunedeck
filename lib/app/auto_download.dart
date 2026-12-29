import 'dart:async';

import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// Where the player finds the downloaded copy of a queue item: YouTube by
/// video id, RSS by episode guid. Local files already are one.
LocalCopyFor localCopyFor(LocalLibrary library) =>
    (item) => switch (item) {
      YoutubeItem(:final videoId) => library.copyFor(videoId: videoId),
      EpisodeItem(:final episode) => library.copyFor(guid: episode.guid),
      LocalItem() => Future.value(),
    };

/// "Download everything I play", one song ahead: the next track is fetched
/// once, as the file that then plays, and not a second time as a stream. That
/// halves what a phone loads for a queue, and its radio can sleep in between.
DownloadAhead downloadAhead(
  DownloadsController downloads,
  LocalLibrary library,
  SettingsController settings,
) => (track) {
  if (!settings.value.autoDownload || track.live) return false;
  unawaited(_download(downloads, library, track));
  return true;
};

// Waits for the library's first load, so a track downloaded in an earlier
// session is not fetched again right after start-up.
Future<void> _download(
  DownloadsController downloads,
  LocalLibrary library,
  Track track,
) async {
  if (await library.copyFor(videoId: track.videoId) != null) return;
  await downloads.startTrack(track.videoId, title: track.title);
}

/// "Download everything I play": when a YouTube track or RSS episode starts
/// playing, download it in the background through the root
/// [DownloadsController], unless it is already on disk or downloading.
///
/// YouTube items are skipped on hosts without YouTube (desktop/web), where
/// only RSS episodes are downloaded.
class AutoDownloader {
  /// Follows [player] until [dispose].
  new({
    required this.player,
    required this.downloads,
    required this.library,
    required this.settings,
    required this.youtubeAvailable,
  }) {
    player.addListener(_check);
  }

  /// The player whose items are downloaded.
  final PlayerController player;

  /// The one downloads controller (dedupes running jobs).
  final DownloadsController downloads;

  /// What is on disk already.
  final LocalLibrary library;

  /// The "Download everything I play" switch.
  final SettingsController settings;

  /// Whether YouTube downloads are possible on this host.
  final bool youtubeAvailable;

  QueueItem? _handled;

  void _check() {
    final item = player.current;
    if (item == null || !player.playing || identical(item, _handled)) return;
    _handled = item;
    if (settings.value.autoDownload) unawaited(_start(item));
  }

  Future<void> _start(QueueItem item) async {
    switch (item) {
      // A live stream has no end to download.
      case YoutubeItem(:final track) when youtubeAvailable && !track.live:
        await _download(downloads, library, track);
      case EpisodeItem(:final episode):
        if (await library.copyFor(guid: episode.guid) != null) return;
        await downloads.startEpisode(episode);
      case YoutubeItem() || LocalItem():
        return;
    }
  }

  /// Stops following the player.
  void dispose() => player.removeListener(_check);
}
