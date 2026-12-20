/// The `Backend` interface (one method per DOCS-api.md row) and errors.
library;

import 'package:tunedeck_backend/src/browse_models.dart';
import 'package:tunedeck_backend/src/local_models.dart';
import 'package:tunedeck_backend/src/music_models.dart';
import 'package:tunedeck_backend/src/sponsor_models.dart';

export 'package:tunedeck_backend/src/backend_errors.dart';

/// `search_music` filter.
enum MusicFilter {
  /// Songs.
  songs,

  /// Albums.
  albums,

  /// Artists.
  artists,

  /// Playlists.
  playlists,

  /// YouTube Music podcasts.
  podcasts,
}

/// `search_youtube` filter.
enum YoutubeFilter {
  /// Videos (tracks).
  videos,

  /// Channels.
  channels,

  /// Playlists.
  playlists,
}

/// `rate_song` value.
enum Rating {
  /// Thumbs up.
  like,

  /// Thumbs down.
  dislike,

  /// Clear rating.
  indifferent,
}

/// Everything the UI may ask of the Python core.
abstract interface class Backend {
  /// Host feature flags.
  Future<Capabilities> capabilities();

  /// Loaded yt-dlp version.
  Future<String?> ytdlpVersion();

  /// Fetch the newest yt-dlp master build; returns the loaded version.
  Future<String> ytdlpUpdate();

  /// Login state.
  Future<AuthStatus> authStatus();

  /// Store captured YouTube Music cookies (Cookie header form).
  Future<AuthStatus> authSetCookies(String cookies);

  /// Forget cookies.
  Future<void> authLogout();

  /// Search the YouTube Music catalogue.
  Future<List<Track>> searchMusic(String query, MusicFilter filter);

  /// Non-song hits for [filter] (albums, artists, playlists, podcasts).
  Future<List<Collection>> searchCollections(String query, MusicFilter filter);

  /// Open a browsable [Collection] (not artist / channel): title, tracks.
  Future<(String, List<Track>)> browse(String browseId, CollectionKind kind);

  /// Search all of YouTube (videos play audio-only): videos -> items,
  /// channels / playlists -> collections; [page] 0-based, 20 rows each.
  /// [sort] / [uploaded] / [duration] (YouTube's own) apply to videos only.
  Future<Listing> searchYoutube(
    String query, {
    YoutubeFilter filter = YoutubeFilter.videos,
    int page = 0,
    YoutubeSort? sort,
    YoutubeUploaded? uploaded,
    YoutubeDuration? duration,
  });

  /// Exact upload date, comment count, ... of one video (slow; cached).
  Future<VideoDetails> videoDetails(String videoId);

  /// A YouTube Music artist page (shelf previews).
  Future<ArtistPage> artist(String artistId);

  /// The whole list behind one artist shelf.
  Future<Listing> artistSection(String artistId, ArtistSectionKey section);

  /// One page (0-based, 50 each) of a YouTube channel tab, newest first.
  Future<ChannelPage> channel(String channelId, ChannelTab tab, {int page = 0});

  /// YouTube Music "Start radio" from [videoId]. Extend the queue by calling
  /// again with its last track's id and the returned [RadioPage.playlistId].
  Future<RadioPage> radio(String videoId, {String? playlistId});

  /// Home feed rows.
  Future<List<Section>> home();

  /// Liked songs.
  Future<List<Track>> likedSongs({int? limit});

  /// Library playlists.
  Future<List<Playlist>> libraryPlaylists();

  /// One playlist and its tracks.
  Future<(Playlist, List<Track>)> playlist(String id);

  /// Like / dislike / clear.
  Future<void> rateSong(String videoId, Rating rating);

  /// Create a playlist; returns its id.
  Future<String> createPlaylist(String title, {String? description});

  /// Append tracks to a playlist.
  Future<void> addPlaylistItems(String playlistId, List<String> videoIds);

  /// Remove tracks from a playlist.
  Future<void> removePlaylistItems(String playlistId, List<String> videoIds);

  /// Report a play to YouTube Music history.
  Future<void> addHistoryItem(String videoId);

  /// Resolve the best audio stream for a video.
  Future<StreamInfo> extractAudio(
    String videoId, {
    ExtractMode mode = ExtractMode.auto,
  });

  /// Start downloading a YouTube track.
  Future<DownloadJob> downloadTrack(String videoId);

  /// Start downloading an RSS episode.
  Future<DownloadJob> downloadEpisode(Episode episode);

  /// Poll a download.
  Future<DownloadJob> downloadStatus(String jobId);

  /// Finished downloads.
  Future<List<LocalTrack>> downloadsList();

  /// Deletes downloaded / found files (paths from [downloadsList]); one
  /// path the core does not own fails the whole call, deleting nothing.
  Future<DeleteResult> deleteLocal(List<String> paths);

  /// The Downloads screen's saved view (opaque JSON), or `null`.
  Future<Json?> loadDownloadsView();

  /// Replaces the saved Downloads view.
  Future<void> saveDownloadsView(Json view);

  /// Re-checks every YouTube download's audio track (and title); replaces
  /// AI dubs in place where an original exists. With [once] the core runs
  /// it only the first time (its own marker) and answers `skipped` after.
  Future<AuditResult> auditDownloads({bool once = false});

  /// Podcast directory search (iTunes).
  Future<List<Feed>> rssSearch(String query);

  /// Subscribe to a feed URL.
  Future<Feed> rssSubscribe(String feedUrl);

  /// Unsubscribe.
  Future<void> rssUnsubscribe(String feedUrl);

  /// Current subscriptions.
  Future<List<Feed>> rssSubscriptions();

  /// Episodes of one feed, optionally refetched.
  Future<List<Episode>> rssEpisodes(String feedUrl, {bool refresh = false});

  /// SponsorBlock segments of a video (cached by the core).
  Future<List<SponsorSegment>> sponsorSegments(String videoId);

  /// Persisted app settings.
  Future<AppSettings> settings();

  /// Changes some settings; returns all of them.
  Future<AppSettings> updateSettings({
    bool? autoDownload,
    bool? sponsorblock,
    Map<SponsorCategory, bool>? categories,
    String? encoderUrl,
    String? encoderToken,
  });

  /// The player queue snapshot [saveQueue] stored last (opaque JSON), or
  /// `null` when there is none.
  Future<Json?> loadQueue();

  /// Replaces the stored player queue snapshot.
  Future<void> saveQueue(Json snapshot);

  /// The resume point [savePosition] stored for [key], or `null`.
  Future<Duration?> loadPosition(String key);

  /// Stores the resume point of [key]; `null` clears it.
  Future<void> savePosition(String key, Duration? position);
}
