/// In-memory [Backend] for widget tests and UI work without a host.
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/fake_prefs.dart';
import 'package:tunedeck_backend/src/fake_rss.dart';
import 'package:tunedeck_backend/src/local_models.dart';
import 'package:tunedeck_backend/src/music_models.dart';

/// Deterministic fake: a few tracks, one playlist, one feed, instant jobs.
class FakeBackend with FakeRss, FakePrefs implements Backend {
  /// Creates the fake; [youtubeAvailable] false mimics the desktop host.
  new({this.youtubeAvailable = true, this.loggedIn = true});

  @override
  final bool youtubeAvailable;

  /// Whether library calls succeed.
  bool loggedIn;

  /// Seed catalogue; ids are `fake-<n>`.
  final List<Track> tracks = [
    for (var i = 1; i <= 5; i++)
      Track(
        videoId: 'fake-$i',
        title: 'Fake song $i',
        artists: const ['Fake Artist'],
        durationS: 180 + i,
      ),
  ];

  final Set<String> _liked = {'fake-1', 'fake-2'};
  final Map<String, List<String>> _playlists = {
    'PL1': ['fake-1', 'fake-3'],
  };
  final Map<String, String> _playlistTitles = {'PL1': 'Fake playlist'};
  final Map<String, DownloadJob> _jobs = {};
  final List<LocalTrack> _downloads = [];

  /// Every video id reported via [addHistoryItem], in order.
  final List<String> history = [];

  void _needYoutube({bool auth = false}) {
    if (!youtubeAvailable) {
      throw const BackendException(ErrorCode.youtubeUnavailable, 'fake');
    }
    if (auth && !loggedIn) {
      throw const BackendException(ErrorCode.notLoggedIn, 'fake');
    }
  }

  Track _track(String id) => tracks.firstWhere(
    (t) => t.videoId == id,
    orElse: () => throw BackendException(ErrorCode.notFound, id),
  );

  @override
  Future<Capabilities> capabilities() async => Capabilities(
    youtubeAvailable: youtubeAvailable,
    ytdlpVersion: youtubeAvailable ? '2026.10.10.211620' : null,
  );

  @override
  Future<String?> ytdlpVersion() async => (await capabilities()).ytdlpVersion;

  @override
  Future<String> ytdlpUpdate() async {
    _needYoutube();
    return '2026.10.10.211620';
  }

  @override
  Future<AuthStatus> authStatus() async =>
      AuthStatus(loggedIn: loggedIn, accountName: loggedIn ? 'Fake' : null);

  @override
  Future<AuthStatus> authSetCookies(String cookies) async {
    _needYoutube();
    loggedIn = cookies.contains('SAPISID');
    return await authStatus();
  }

  @override
  Future<void> authLogout() async => loggedIn = false;

  @override
  Future<List<Track>> searchMusic(String query, MusicFilter filter) async {
    _needYoutube();
    return [
      for (final t in tracks)
        if (t.title.contains(query)) t,
    ];
  }

  @override
  Future<List<Collection>> searchCollections(
    String query,
    MusicFilter filter,
  ) async {
    _needYoutube();
    return [
      const Collection(
        browseId: 'MPRE-fake',
        kind: CollectionKind.album,
        title: 'Fake album',
        subtitle: 'Fake Artist',
      ),
    ];
  }

  @override
  Future<(String, List<Track>)> browse(
    String browseId,
    CollectionKind kind,
  ) async {
    _needYoutube();
    return (browseId == 'MPRE-fake' ? 'Fake album' : browseId, tracks);
  }

  @override
  Future<List<Track>> searchYoutube(String query) =>
      searchMusic(query, MusicFilter.songs);

  @override
  Future<List<Section>> home() async {
    _needYoutube(auth: true);
    return [Section(title: 'Quick picks', items: tracks)];
  }

  @override
  Future<List<Track>> likedSongs({int? limit}) async {
    _needYoutube(auth: true);
    final liked = [for (final id in _liked) _track(id)];
    return limit == null ? liked : liked.take(limit).toList();
  }

  @override
  Future<List<Playlist>> libraryPlaylists() async {
    _needYoutube(auth: true);
    return [
      for (final e in _playlists.entries)
        Playlist(
          id: e.key,
          title: _playlistTitles[e.key]!,
          count: e.value.length,
        ),
    ];
  }

  @override
  Future<(Playlist, List<Track>)> playlist(String id) async {
    final header = (await libraryPlaylists()).firstWhere(
      (p) => p.id == id,
      orElse: () => throw BackendException(ErrorCode.notFound, id),
    );
    return (header, [for (final v in _playlists[id]!) _track(v)]);
  }

  @override
  Future<void> rateSong(String videoId, Rating rating) async {
    _needYoutube(auth: true);
    _track(videoId);
    rating == Rating.like ? _liked.add(videoId) : _liked.remove(videoId);
  }

  @override
  Future<String> createPlaylist(String title, {String? description}) async {
    _needYoutube(auth: true);
    final id = 'PL${_playlists.length + 1}';
    _playlists[id] = [];
    _playlistTitles[id] = title;
    return id;
  }

  @override
  Future<void> addPlaylistItems(String playlistId, List<String> ids) async {
    await playlist(playlistId);
    _playlists[playlistId]!.addAll(ids);
  }

  @override
  Future<void> removePlaylistItems(String playlistId, List<String> ids) async {
    await playlist(playlistId);
    _playlists[playlistId]!.removeWhere(ids.contains);
  }

  @override
  Future<void> addHistoryItem(String videoId) async {
    _needYoutube(auth: true);
    history.add(videoId);
  }

  @override
  Future<StreamInfo> extractAudio(String id, {ExtractMode mode = .auto}) async {
    _needYoutube();
    final t = _track(id);
    return StreamInfo(
      url: 'https://example.invalid/$id.m4a',
      title: t.title,
      durationS: t.durationS,
      mime: 'audio/mp4',
    );
  }

  DownloadJob _finish(
    String title,
    TrackSource source, {
    String? videoId,
    String? guid,
  }) {
    final id = 'job-${_jobs.length + 1}';
    final path = '/fake/music/$id.m4a';
    _downloads.add(
      LocalTrack(
        path: path,
        title: title,
        source: source,
        videoId: videoId,
        guid: guid,
      ),
    );
    return _jobs[id] = DownloadJob(
      jobId: id,
      state: JobState.done,
      progress: 1,
      path: path,
    );
  }

  @override
  Future<DownloadJob> downloadTrack(String videoId) async {
    _needYoutube();
    return _finish(
      _track(videoId).title,
      TrackSource.youtube,
      videoId: videoId,
    );
  }

  @override
  Future<DownloadJob> downloadEpisode(Episode episode) async =>
      _finish(episode.title, TrackSource.rss, guid: episode.guid);

  @override
  Future<DownloadJob> downloadStatus(String jobId) async =>
      _jobs[jobId] ?? (throw BackendException(ErrorCode.notFound, jobId));

  @override
  Future<List<LocalTrack>> downloadsList() async => List.of(_downloads);
}
