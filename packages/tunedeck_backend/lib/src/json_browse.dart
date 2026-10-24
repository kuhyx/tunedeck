/// Search / browse / artist / channel half of `JsonBackend` (250-line cap).
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/browse_models.dart';
import 'package:tunedeck_backend/src/music_models.dart';

/// Catalogue methods over [request]; mixed into `JsonBackend`.
mixin JsonBrowse implements Backend {
  /// Sends one call; throws `BackendException` on an error reply.
  Future<Json> request(String method, [Json params = const {}]);

  @override
  Future<List<Track>> searchMusic(String query, MusicFilter filter) async =>
      Track.listFrom(
        (await request('search_music', {
          'query': query,
          'filter': filter.name,
        }))['items'],
      );

  @override
  Future<List<Collection>> searchCollections(
    String query,
    MusicFilter filter,
  ) async => Collection.listFrom(
    (await request('search_music', {
      'query': query,
      'filter': filter.name,
    }))['collections'],
  );

  @override
  Future<(String, List<Track>)> browse(
    String browseId,
    CollectionKind kind,
  ) async {
    final r = await request('browse', {
      'browse_id': browseId,
      'kind': kind.wire,
    });
    return (r['title']! as String, Track.listFrom(r['items']));
  }

  @override
  Future<Listing> searchYoutube(
    String query, {
    YoutubeFilter filter = YoutubeFilter.videos,
    int page = 0,
    YoutubeSort? sort,
    YoutubeUploaded? uploaded,
    YoutubeDuration? duration,
  }) async => Listing.fromJson(
    // Defaults stay off the wire: a plain search sends what it always did.
    await request('search_youtube', {
      'query': query,
      'filter': filter.name,
      if (page > 0) 'page': page,
      'sort': ?sort?.wire,
      'uploaded': ?uploaded?.name,
      'duration': ?duration?.name,
    }),
  );

  @override
  Future<VideoDetails> videoDetails(String videoId) async =>
      VideoDetails.fromJson(
        await request('video_details', {'video_id': videoId}),
      );

  @override
  Future<RadioPage> radio(String videoId, {String? playlistId}) async =>
      RadioPage.fromJson(
        await request('radio', {
          'video_id': videoId,
          'playlist_id': ?playlistId,
        }),
      );

  @override
  Future<ArtistPage> artist(String artistId) async =>
      ArtistPage.fromJson(await request('artist', {'artist_id': artistId}));

  @override
  Future<Listing> artistSection(
    String artistId,
    ArtistSectionKey section,
  ) async => Listing.fromJson(
    await request('artist_section', {
      'artist_id': artistId,
      'section': section.name,
    }),
  );

  @override
  Future<ChannelPage> channel(
    String channelId,
    ChannelTab tab, {
    int page = 0,
  }) async => ChannelPage.fromJson(
    await request('channel', {
      'channel_id': channelId,
      'tab': tab.name,
      'page': page,
    }),
  );
}
