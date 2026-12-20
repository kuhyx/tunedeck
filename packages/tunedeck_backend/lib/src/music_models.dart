/// YouTube-side value types mirroring the shapes in DOCS-api.md.
library;

import 'package:tunedeck_backend/src/browse_models.dart';
import 'package:tunedeck_backend/src/search_models.dart';

export 'package:tunedeck_backend/src/search_models.dart';
export 'package:tunedeck_backend/src/stream_info.dart';

/// A decoded JSON object.
typedef Json = Map<String, Object?>;

/// Parses a JSON list with [f], treating `null` as empty.
List<T> listOf<T>(Object? v, T Function(Json) f) =>
    (v as List<Object?>? ?? const []).cast<Json>().map(f).toList();

/// A playable YouTube / YouTube Music item.
class Track {
  /// Creates a track.
  const new({
    required this.videoId,
    required this.title,
    this.artists = const [],
    this.album,
    this.durationS,
    this.thumbnail,
    this.liked,
    this.setVideoId,
    this.artistIds = const [],
    this.channelId,
    this.live = false,
    this.viewCount,
    this.published,
    this.commentCount,
  });

  /// Parses the contract's Track shape.
  factory fromJson(Json j) => Track(
    videoId: j['video_id']! as String,
    title: j['title']! as String,
    artists: (j['artists'] as List<Object?>? ?? const []).cast<String>(),
    album: j['album'] as String?,
    durationS: j['duration_s'] as int?,
    thumbnail: j['thumbnail'] as String?,
    liked: j['liked'] as bool?,
    setVideoId: j['set_video_id'] as String?,
    artistIds: (j['artist_ids'] as List<Object?>? ?? const []).cast<String?>(),
    channelId: j['channel_id'] as String?,
    live: j['live'] as bool? ?? false,
    viewCount: j['view_count'] as int?,
    published: epochSeconds(j['published']),
  );

  /// YouTube video id.
  final String videoId;

  /// Display title.
  final String title;

  /// Artist / channel names.
  final List<String> artists;

  /// Album name, if any.
  final String? album;

  /// Length in seconds.
  final int? durationS;

  /// Thumbnail URL.
  final String? thumbnail;

  /// Like state, when the server reported it.
  final bool? liked;

  /// Playlist-entry id (needed to remove from a playlist).
  final String? setVideoId;

  /// YouTube Music artist ids, parallel to [artists]; `null` = no page.
  final List<String?> artistIds;

  /// The uploading YouTube channel (every all-of-YouTube row has one).
  final String? channelId;

  /// A stream that is live right now.
  final bool live;

  /// Total views, when the row carried them.
  final int? viewCount;

  /// Upload time: approximate on a search row ("3 years ago"), exact after
  /// [withDetails]. Show it as an age only.
  final DateTime? published;

  /// Comment count; only [withDetails] knows it (not in the Track wire shape).
  final int? commentCount;

  /// This row with what `video_details` found; unknown fields keep the row's.
  Track withDetails(VideoDetails d) => Track(
    videoId: videoId,
    title: title,
    artists: artists,
    album: album,
    durationS: durationS,
    thumbnail: thumbnail,
    liked: liked,
    setVideoId: setVideoId,
    artistIds: artistIds,
    channelId: channelId,
    live: live,
    viewCount: d.viewCount ?? viewCount,
    published: d.timestamp ?? d.uploadDate ?? published,
    commentCount: d.commentCount ?? commentCount,
  );

  /// `(name, id)` of every artist with a page, paired by index.
  List<(String, String)> get artistLinks => [
    for (var i = 0; i < artists.length && i < artistIds.length; i++)
      if (artistIds[i] case final String id) (artists[i], id),
  ];

  /// Parses a JSON list of tracks.
  static List<Track> listFrom(Object? v) => listOf(v, Track.fromJson);
}

/// A YouTube Music playlist header.
class Playlist {
  /// Creates a playlist header.
  const new({
    required this.id,
    required this.title,
    this.count,
    this.thumbnail,
  });

  /// Parses the contract's Playlist shape.
  factory fromJson(Json j) => Playlist(
    id: j['id']! as String,
    title: j['title'] as String? ?? '',
    count: j['count'] as int?,
    thumbnail: j['thumbnail'] as String?,
  );

  /// Playlist id.
  final String id;

  /// Display title.
  final String title;

  /// Track count.
  final int? count;

  /// Thumbnail URL.
  final String? thumbnail;

  /// Parses a JSON list of playlists.
  ///
  /// A row without an id cannot be opened, so it is skipped, not thrown on.
  static List<Playlist> listFrom(Object? v) => [
    for (final j in (v as List<Object?>? ?? const []).cast<Json>())
      if (j['id'] != null) Playlist.fromJson(j),
  ];
}

/// A titled row of the home feed: songs, then mixes / playlists / albums.
class Section {
  /// Creates a section.
  const new({
    required this.title,
    required this.items,
    this.collections = const [],
  });

  /// Parses the contract's Section shape.
  factory fromJson(Json j) => Section(
    title: j['title']! as String,
    items: Track.listFrom(j['items']),
    collections: Collection.listFrom(j['collections']),
  );

  /// Row title.
  final String title;

  /// Row songs.
  final List<Track> items;

  /// Row mixes, playlists, albums and artists (opened, not played).
  final List<Collection> collections;

  /// Whether the row has nothing to show.
  bool get isEmpty => items.isEmpty && collections.isEmpty;
}

/// One page of a YouTube Music radio (`radio`), the seed track excluded.
class RadioPage {
  /// Creates a page.
  const new({required this.playlistId, this.tracks = const []});

  /// Parses `{playlist_id, tracks}`.
  factory fromJson(Json j) => RadioPage(
    playlistId: j['playlist_id']! as String,
    tracks: Track.listFrom(j['tracks']),
  );

  /// The radio's playlist; pass it back to extend the same radio.
  final String playlistId;

  /// Tracks after the seed, without repeats within the page.
  final List<Track> tracks;
}

/// Feature availability reported by the host.
class Capabilities {
  /// Creates capabilities.
  const new({required this.youtubeAvailable, this.ytdlpVersion});

  /// Parses the `capabilities` result.
  factory fromJson(Json j) => Capabilities(
    youtubeAvailable: j['youtube_available']! as bool,
    ytdlpVersion: j['ytdlp_version'] as String?,
  );

  /// False on desktop (PC blocks YouTube by design): hide YouTube UI.
  final bool youtubeAvailable;

  /// Loaded yt-dlp master build, if any.
  final String? ytdlpVersion;
}

/// Login state.
class AuthStatus {
  /// Creates an auth status.
  const new({required this.loggedIn, this.accountName});

  /// Parses `auth_status` / `auth_set_cookies` results.
  factory fromJson(Json j) => AuthStatus(
    loggedIn: j['logged_in']! as bool,
    accountName: j['account_name'] as String?,
  );

  /// Whether YouTube Music cookies are valid.
  final bool loggedIn;

  /// Account display name.
  final String? accountName;
}
