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

/// "Download everything I play": once a YouTube track or RSS episode has been
/// played for [kept], download it in the background through the root
/// [DownloadsController], unless it is already on disk or downloading.
///
/// The next track is fetched at the same moment, as the file that then plays,
/// and not a second time as a stream. So a phone's radio is on once per song
/// and sleeps in between, and a song that is skipped at once costs neither its
/// own file nor that of the song behind it.
///
/// YouTube items are skipped on hosts without YouTube (desktop/web), where
/// only RSS episodes are downloaded.
class AutoDownloader {
  /// Downloads nothing until it is told whom to [follow].
  new({
    required this.downloads,
    required this.library,
    required this.settings,
    required this.youtubeAvailable,
  });

  /// An item that plays this long is no mere taste on the way to another one.
  static const Duration kept = Duration(seconds: 20);

  /// The player whose items are downloaded.
  PlayerController? _player;

  /// The one downloads controller (dedupes running jobs).
  final DownloadsController downloads;

  /// What is on disk already.
  final LocalLibrary library;

  /// The "Download everything I play" switch.
  final SettingsController settings;

  /// Whether YouTube downloads are possible on this host.
  final bool youtubeAvailable;

  QueueItem? _handled;
  Timer? _timer;

  /// Whether the item that plays now has been played for [kept].
  bool _kept = false;

  /// The next track, until its download starts.
  Track? _next;

  /// Follows [player] until [dispose].
  void follow(PlayerController player) {
    _player = player;
    player.addListener(_check);
  }

  void _check() {
    final player = _player!;
    final item = player.current;
    if (item == null || !player.playing || identical(item, _handled)) return;
    _handled = item;
    _kept = false;
    _timer?.cancel();
    _timer = Timer(kept, () {
      _kept = true;
      if (settings.value.autoDownload) unawaited(_start(item));
      _startNext();
    });
  }

  /// The player's [DownloadAhead]: whether [track] is going to be a file.
  bool ahead(Track track) {
    if (!youtubeAvailable || !settings.value.autoDownload || track.live) {
      return false;
    }
    _next = track;
    // A song tapped just now has not reached [_check] yet.
    if (_kept && identical(_player?.current, _handled)) _startNext();
    return true;
  }

  void _startNext() {
    final next = _next;
    _next = null;
    if (next == null || !settings.value.autoDownload) return;
    unawaited(_download(downloads, library, next));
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
  void dispose() {
    _timer?.cancel();
    _player?.removeListener(_check);
  }
}
