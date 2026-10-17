/// YouTube-side value types mirroring the shapes in DOCS-api.md.
library;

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
    title: j['title']! as String,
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
  static List<Playlist> listFrom(Object? v) => listOf(v, Playlist.fromJson);
}

/// A titled row of tracks on the home feed.
class Section {
  /// Creates a section.
  const new({required this.title, required this.items});

  /// Parses the contract's Section shape.
  factory fromJson(Json j) =>
      Section(title: j['title']! as String, items: Track.listFrom(j['items']));

  /// Row title.
  final String title;

  /// Row contents.
  final List<Track> items;
}

/// A resolved audio stream; [headers] must be sent with every request.
class StreamInfo {
  /// Creates stream info.
  const new({
    required this.url,
    required this.title,
    this.headers = const {},
    this.durationS,
    this.thumbnail,
    this.mime,
    this.live = false,
    this.source,
  });

  /// Parses the contract's StreamInfo shape.
  factory fromJson(Json j) => StreamInfo(
    url: j['url']! as String,
    title: j['title']! as String,
    headers: (j['headers'] as Map<String, Object?>? ?? const {})
        .cast<String, String>(),
    durationS: j['duration_s'] as int?,
    thumbnail: j['thumbnail'] as String?,
    mime: j['mime'] as String?,
    live: j['live'] as bool? ?? false,
    source: j['source'] as String?,
  );

  /// Direct media URL.
  final String url;

  /// Display title.
  final String title;

  /// HTTP headers the media server expects.
  final Map<String, String> headers;

  /// Length in seconds.
  final int? durationS;

  /// Thumbnail URL.
  final String? thumbnail;

  /// MIME type.
  final String? mime;

  /// An HLS manifest of a stream that is running now.
  final bool live;

  /// Which extractor answered (`innertube` / `ytdlp`), for latency logs.
  final String? source;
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
