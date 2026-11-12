import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// [FakeBackend] whose chosen methods throw or wait on demand.
class FlakyBackend extends FakeBackend {
  FlakyBackend({super.youtubeAvailable, super.loggedIn});

  /// `method` or `method:arg` (as recorded in [calls]) -> error thrown.
  final Map<String, BackendException> failures = {};

  /// When true every list-returning method answers with an empty list.
  bool empty = false;

  /// When true `playlist` answers with no tracks.
  bool emptyPlaylist = false;

  /// When set, `rateSong` waits for it before answering.
  Completer<void>? rateGate;

  /// Calls recorded as `method:arg`.
  final List<String> calls = [];

  void _gate(String method, [String arg = '']) {
    calls.add('$method:$arg');
    final f = failures['$method:$arg'] ?? failures[method];
    if (f != null) {
      throw f;
    }
  }

  @override
  Future<void> rateSong(String videoId, Rating rating) async {
    calls.add('rateSong:$videoId/${rating.name}');
    await rateGate?.future;
    if (failures['rateSong'] case final f?) {
      throw f;
    }
    await super.rateSong(videoId, rating);
  }

  @override
  Future<DownloadJob> downloadTrack(String videoId) async {
    _gate('downloadTrack', videoId);
    return super.downloadTrack(videoId);
  }

  @override
  Future<void> removePlaylistItems(String playlistId, List<String> ids) async {
    _gate('removePlaylistItems', ids.join(','));
    await super.removePlaylistItems(playlistId, ids);
  }

  @override
  Future<String> createPlaylist(String title, {String? description}) async {
    _gate('createPlaylist', title);
    return super.createPlaylist(title, description: description);
  }

  @override
  Future<void> addPlaylistItems(String playlistId, List<String> ids) async {
    _gate('addPlaylistItems', '$playlistId/${ids.join(',')}');
    await super.addPlaylistItems(playlistId, ids);
  }

  @override
  Future<List<Track>> searchMusic(String query, MusicFilter filter) async {
    _gate('searchMusic', '$query/${filter.name}');
    if (empty) return [];
    return musicRows ?? super.searchMusic(query, filter);
  }

  @override
  Future<List<Collection>> searchCollections(
    String query,
    MusicFilter filter,
  ) async {
    _gate('searchCollections', '$query/${filter.name}');
    return empty ? [] : super.searchCollections(query, filter);
  }

  @override
  Future<(String, List<Track>)> browse(
    String browseId,
    CollectionKind kind,
  ) async {
    _gate('browse', '$browseId/${kind.name}');
    final (title, items) = await super.browse(browseId, kind);
    return (title, emptyPlaylist ? <Track>[] : items);
  }

  /// When set, `searchYoutube` answers page `n` with `youtubePages[n]`.
  List<Listing>? youtubePages;

  /// When set, `searchMusic` answers these rows.
  List<Track>? musicRows;

  /// `searchYoutube` page `n` waits for `youtubeGates[n]` before answering.
  final Map<int, Future<void>> youtubeGates = {};

  @override
  Future<Listing> searchYoutube(
    String query, {
    YoutubeFilter filter = YoutubeFilter.videos,
    int page = 0,
    YoutubeSort? sort,
    YoutubeUploaded? uploaded,
    YoutubeDuration? duration,
  }) async {
    // Default calls keep the short `query/filter` form older tests expect.
    final extra = [
      if (page > 0) 'p$page',
      if (sort != null) 'sort=${sort.name}',
      if (uploaded != null) 'uploaded=${uploaded.name}',
      if (duration != null) 'duration=${duration.name}',
    ].map((e) => '/$e').join();
    _gate('searchYoutube', '$query/${filter.name}$extra');
    await youtubeGates[page];
    if (empty) return const Listing();
    final pages = youtubePages;
    if (pages != null) return pages[page];
    return super.searchYoutube(
      query,
      filter: filter,
      page: page,
      sort: sort,
      uploaded: uploaded,
      duration: duration,
    );
  }

  @override
  Future<VideoDetails> videoDetails(String videoId) async {
    _gate('videoDetails', videoId);
    return super.videoDetails(videoId);
  }

  @override
  Future<ArtistPage> artist(String artistId) async {
    _gate('artist', artistId);
    return super.artist(artistId);
  }

  @override
  Future<Listing> artistSection(
    String artistId,
    ArtistSectionKey section,
  ) async {
    _gate('artistSection', '$artistId/${section.name}');
    return empty ? const Listing() : super.artistSection(artistId, section);
  }

  @override
  Future<ChannelPage> channel(
    String channelId,
    ChannelTab tab, {
    int page = 0,
  }) async {
    _gate('channel', '$channelId/${tab.name}/$page');
    if (empty) return const ChannelPage(title: 'Empty');
    return super.channel(channelId, tab, page: page);
  }

  @override
  Future<List<Track>> likedSongs({int? limit}) async {
    _gate('likedSongs');
    return empty ? [] : super.likedSongs(limit: limit);
  }

  @override
  Future<List<Section>> home() async {
    _gate('home');
    return empty ? [] : super.home();
  }

  @override
  Future<List<Playlist>> libraryPlaylists() async {
    _gate('libraryPlaylists');
    return empty ? [] : super.libraryPlaylists();
  }

  @override
  Future<(Playlist, List<Track>)> playlist(String id) async {
    _gate('playlist', id);
    final (header, items) = await super.playlist(id);
    return (header, emptyPlaylist ? <Track>[] : items);
  }

  @override
  Future<AuthStatus> authSetCookies(String cookies) async {
    _gate('authSetCookies', cookies);
    return super.authSetCookies(cookies);
  }

  @override
  Future<Capabilities> capabilities() async {
    _gate('capabilities');
    return super.capabilities();
  }
}

const notLoggedIn = BackendException(ErrorCode.notLoggedIn, 'login first');
const ytUnavailable = BackendException(ErrorCode.youtubeUnavailable, 'blocked');
const networkDown = BackendException(ErrorCode.network, 'offline');

/// Pumps [child] in a dark-themed app and settles.
Future<void> pumpApp(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildDarkTheme(),
      home: Scaffold(body: child),
    ),
  );
  await tester.pump();
  await tester.pump();
}
