/// [Backend] over any JSON [Transport] (MethodChannel or HTTP).
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/json_browse.dart';
import 'package:tunedeck_backend/src/local_models.dart';
import 'package:tunedeck_backend/src/music_models.dart';
import 'package:tunedeck_backend/src/read_retry.dart';
import 'package:tunedeck_backend/src/sponsor_models.dart';

/// Carries one `call(method, params)` to the core and returns its JSON.
// One-method interface on purpose: hosts implement it, tests fake it.
abstract interface class Transport {
  /// Sends [method] with [params]; returns the raw result object.
  Future<Json> call(String method, Json params);
}

/// The real backend: names and shapes exactly as DOCS-api.md.
class JsonBackend with JsonBrowse implements Backend {
  /// Wraps [transport].
  new(this._transport);

  final Transport _transport;

  @override
  Future<Json> request(String method, [Json params = const {}]) =>
      _call(method, params);

  Future<Json> _call(String method, [Json params = const {}]) async {
    for (var attempt = 0; ; attempt++) {
      final r = await _transport.call(method, params);
      if (r['error'] case final Json e) {
        final code = ErrorCode.parse(e['code']);
        final message = e['message'] as String? ?? '';
        if (attempt == 0 && retriesTruncatedRead(method, code, message)) {
          continue;
        }
        throw BackendException(code, message);
      }
      return r;
    }
  }

  @override
  Future<Capabilities> capabilities() async =>
      Capabilities.fromJson(await _call('capabilities'));

  @override
  Future<String?> ytdlpVersion() async =>
      (await _call('ytdlp_version'))['version'] as String?;

  @override
  Future<String> ytdlpUpdate() async =>
      (await _call('ytdlp_update'))['version']! as String;

  @override
  Future<AuthStatus> authStatus() async =>
      AuthStatus.fromJson(await _call('auth_status'));

  @override
  Future<AuthStatus> authSetCookies(String cookies) async =>
      AuthStatus.fromJson(
        await _call('auth_set_cookies', {'cookies': cookies}),
      );

  @override
  Future<void> authLogout() => _call('auth_logout');

  @override
  Future<List<Section>> home() async =>
      listOf((await _call('home'))['sections'], Section.fromJson);

  @override
  Future<List<Track>> likedSongs({int? limit}) async =>
      Track.listFrom((await _call('liked_songs', {'limit': limit}))['items']);

  @override
  Future<List<Playlist>> libraryPlaylists() async =>
      Playlist.listFrom((await _call('library_playlists'))['items']);

  @override
  Future<(Playlist, List<Track>)> playlist(String id) async {
    final r = await _call('playlist', {'id': id});
    return (
      Playlist.fromJson({
        ...(r['playlist'] as Json? ?? const {}),
        'id': (r['playlist'] as Json?)?['id'] ?? id,
      }),
      Track.listFrom(r['items']),
    );
  }

  @override
  Future<void> rateSong(String videoId, Rating rating) =>
      _call('rate_song', {'video_id': videoId, 'rating': rating.name});

  @override
  Future<String> createPlaylist(String title, {String? description}) async =>
      (await _call('create_playlist', {
            'title': title,
            'description': description,
          }))['id']!
          as String;

  @override
  Future<void> addPlaylistItems(String playlistId, List<String> videoIds) =>
      _call('add_playlist_items', {
        'playlist_id': playlistId,
        'video_ids': videoIds,
      });

  @override
  Future<void> removePlaylistItems(String playlistId, List<String> videoIds) =>
      _call('remove_playlist_items', {
        'playlist_id': playlistId,
        'video_ids': videoIds,
      });

  @override
  Future<void> addHistoryItem(String videoId) =>
      _call('add_history_item', {'video_id': videoId});

  @override
  Future<StreamInfo> extractAudio(
    String videoId, {
    ExtractMode mode = ExtractMode.auto,
  }) async => StreamInfo.fromJson(
    await _call('extract_audio', {'video_id': videoId, 'mode': mode.name}),
  );

  @override
  Future<DownloadJob> downloadTrack(String videoId) async =>
      DownloadJob.fromJson(
        await _call('download_start', {
          'source': 'youtube',
          'video_id': videoId,
        }),
      );

  @override
  Future<DownloadJob> downloadEpisode(Episode episode) async =>
      DownloadJob.fromJson(
        await _call('download_start', {
          'source': 'rss',
          'episode': episode.toJson(),
        }),
      );

  @override
  Future<DownloadJob> downloadStatus(String jobId) async =>
      DownloadJob.fromJson(await _call('download_status', {'job_id': jobId}));

  @override
  Future<List<LocalTrack>> downloadsList() async =>
      LocalTrack.listFrom((await _call('downloads_list'))['items']);

  @override
  Future<DeleteResult> deleteLocal(List<String> paths) async =>
      DeleteResult.fromJson(await _call('delete_local', {'paths': paths}));

  @override
  Future<Json?> loadDownloadsView() async =>
      (await _call('downloads_view_get'))['view'] as Json?;

  @override
  Future<void> saveDownloadsView(Json view) =>
      _call('downloads_view_set', {'view': view});

  @override
  Future<AuditResult> auditDownloads({bool once = false}) async =>
      AuditResult.fromJson(
        await _call('audit_downloads', {if (once) 'once': true}),
      );

  @override
  Future<List<Feed>> rssSearch(String query) async =>
      Feed.listFrom((await _call('rss_search', {'query': query}))['items']);

  @override
  Future<Feed> rssSubscribe(String feedUrl) async => Feed.fromJson(
    (await _call('rss_subscribe', {'feed_url': feedUrl}))['feed']! as Json,
  );

  @override
  Future<void> rssUnsubscribe(String feedUrl) =>
      _call('rss_unsubscribe', {'feed_url': feedUrl});

  @override
  Future<List<Feed>> rssSubscriptions() async =>
      Feed.listFrom((await _call('rss_subscriptions'))['items']);

  @override
  Future<List<Episode>> rssEpisodes(
    String feedUrl, {
    bool refresh = false,
  }) async => Episode.listFrom(
    (await _call('rss_episodes', {
      'feed_url': feedUrl,
      'refresh': refresh,
    }))['items'],
  );

  @override
  Future<List<SponsorSegment>> sponsorSegments(String videoId) async =>
      SponsorSegment.listFrom(
        (await _call('sponsor_segments', {'video_id': videoId}))['segments'],
      );

  @override
  Future<AppSettings> settings() async =>
      AppSettings.fromJson(await _call('settings_get'));

  @override
  Future<AppSettings> updateSettings({
    bool? autoDownload,
    bool? sponsorblock,
    Map<SponsorCategory, bool>? categories,
    String? encoderUrl,
    String? encoderToken,
  }) async => AppSettings.fromJson(
    await _call('settings_set', {
      'auto_download': ?autoDownload,
      'sponsorblock': ?sponsorblock,
      'encoder_url': ?encoderUrl,
      'encoder_token': ?encoderToken,
      if (categories != null)
        'sponsor_categories': {
          for (final e in categories.entries) e.key.wire: e.value,
        },
    }),
  );

  @override
  Future<Json?> loadQueue() async =>
      (await _call('queue_get'))['snapshot'] as Json?;

  @override
  Future<void> saveQueue(Json snapshot) =>
      _call('queue_set', {'snapshot': snapshot});

  @override
  Future<Duration?> loadPosition(String key) async =>
      switch ((await _call('position_get', {'key': key}))['position_ms']) {
        final int ms => Duration(milliseconds: ms),
        _ => null,
      };

  @override
  Future<void> savePosition(String key, Duration? position) => _call(
    'position_set',
    {'key': key, 'position_ms': position?.inMilliseconds},
  );
}
