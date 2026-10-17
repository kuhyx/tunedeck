/// Catalogue half of `FakeBackend`: searches, browse, one artist with every
/// shelf, one channel with two pages of videos (250-line cap).
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/browse_models.dart';
import 'package:tunedeck_backend/src/music_models.dart';

/// The fake artist every seed track credits.
const String fakeArtistId = 'UC-fake-artist';

/// A second artist, reachable from "Fans also like".
const String fakeOtherArtistId = 'UC-fake-other';

/// The fake channel every seed track was uploaded by.
const String fakeChannelId = 'UC-fake-channel';

const _ytPlaylist = Collection(
  browseId: 'PL-fake-yt',
  kind: CollectionKind.ytPlaylist,
  title: 'Fake YouTube playlist',
  subtitle: 'Fake Channel',
);

const _album = Collection(
  browseId: 'MPRE-fake',
  kind: CollectionKind.album,
  title: 'Fake album',
  subtitle: 'Fake Artist',
);

Track _variant(
  Track t, {
  List<String>? artists,
  List<String?>? ids,
  bool live = false,
}) => Track(
  videoId: t.videoId,
  title: t.title,
  artists: artists ?? t.artists,
  artistIds: ids ?? t.artistIds,
  durationS: t.durationS,
  channelId: t.channelId,
  live: live,
);

/// Searches, `browse`, `artist`, `artist_section` and `channel` over the
/// seed [tracks] (every row stays playable through `extractAudio`).
mixin FakeBrowse implements Backend {
  /// The seed catalogue.
  List<Track> get tracks;

  /// Whether YouTube calls succeed.
  bool get youtubeAvailable;

  void _online() {
    if (!youtubeAvailable) {
      throw const BackendException(ErrorCode.youtubeUnavailable, 'fake');
    }
  }

  /// fake-2 credited to the artist and a guest: the one collab.
  Track get _collab => _variant(
    tracks[1],
    artists: const ['Fake Artist', 'Guest'],
    ids: const [fakeArtistId, 'UC-fake-guest'],
  );

  Map<ArtistSectionKey, Listing> get _shelves => {
    .songs: Listing(items: tracks),
    .albums: const Listing(collections: [_album]),
    .singles: const Listing(
      collections: [
        Collection(
          browseId: 'MPRE-single',
          kind: CollectionKind.album,
          title: 'Fake single',
        ),
      ],
    ),
    .videos: Listing(items: tracks.sublist(3)),
    .playlists: const Listing(
      collections: [
        Collection(
          browseId: 'PL-fake-mix',
          kind: CollectionKind.playlist,
          title: 'Fake Artist mix',
        ),
      ],
    ),
    .related: const Listing(
      collections: [
        Collection(
          browseId: fakeOtherArtistId,
          kind: CollectionKind.artist,
          title: 'Other Artist',
        ),
      ],
    ),
    .collabs: Listing(items: [_collab]),
  };

  @override
  Future<List<Track>> searchMusic(String query, MusicFilter filter) async {
    _online();
    return _matching(query);
  }

  List<Track> _matching(String query) => [
    for (final t in tracks)
      if (t.title.contains(query)) t,
  ];

  @override
  Future<List<Collection>> searchCollections(
    String query,
    MusicFilter filter,
  ) async {
    _online();
    return [
      if (filter == .artists)
        const Collection(
          browseId: fakeArtistId,
          kind: CollectionKind.artist,
          title: 'Fake Artist',
        )
      else
        _album,
    ];
  }

  @override
  Future<(String, List<Track>)> browse(
    String browseId,
    CollectionKind kind,
  ) async {
    _online();
    final title = switch (browseId) {
      'MPRE-fake' => _album.title,
      'PL-fake-yt' => _ytPlaylist.title,
      _ => browseId,
    };
    return (title, tracks);
  }

  @override
  Future<Listing> searchYoutube(
    String query, {
    YoutubeFilter filter = YoutubeFilter.videos,
  }) async {
    _online();
    return switch (filter) {
      .videos => Listing(items: _matching(query)),
      .channels => const Listing(
        collections: [
          Collection(
            browseId: fakeChannelId,
            kind: CollectionKind.channel,
            title: 'Fake Channel',
            subtitle: '1.2K subscribers',
          ),
        ],
      ),
      .playlists => const Listing(collections: [_ytPlaylist]),
    };
  }

  @override
  Future<ArtistPage> artist(String artistId) async {
    _online();
    if (artistId == fakeOtherArtistId) {
      return ArtistPage(
        id: artistId,
        name: 'Other Artist',
        sections: [ArtistSection(key: .songs, title: 'Songs', items: tracks)],
      );
    }
    if (artistId != fakeArtistId) {
      throw BackendException(ErrorCode.notFound, artistId);
    }
    final shelves = _shelves;
    ArtistSection preview(ArtistSectionKey key, String title, {int keep = 3}) {
      final all = shelves[key]!;
      final items = key == .collabs ? <Track>[] : all.items.take(keep).toList();
      return ArtistSection(
        key: key,
        title: title,
        items: items,
        collections: all.collections,
        more: items.length < all.items.length,
      );
    }

    return ArtistPage(
      id: artistId,
      name: 'Fake Artist',
      subscribers: '1.2M',
      sections: [
        preview(.songs, 'Songs'),
        preview(.albums, 'Albums'),
        preview(.singles, 'Singles & EPs'),
        preview(.videos, 'Videos', keep: 1),
        preview(.playlists, 'Playlists'),
        preview(.related, 'Fans also like'),
        preview(.collabs, 'Collaborations'),
      ],
    );
  }

  @override
  Future<Listing> artistSection(
    String artistId,
    ArtistSectionKey section,
  ) async {
    await artist(artistId);
    return artistId == fakeArtistId
        ? _shelves[section]!
        : Listing(items: tracks);
  }

  @override
  Future<ChannelPage> channel(
    String channelId,
    ChannelTab tab, {
    int page = 0,
  }) async {
    _online();
    if (channelId != fakeChannelId) {
      throw BackendException(ErrorCode.notFound, channelId);
    }
    return switch (tab) {
      .videos when page == 0 => ChannelPage(
        title: 'Fake Channel',
        items: tracks.sublist(0, 3),
        nextPage: 1,
      ),
      .videos => ChannelPage(title: 'Fake Channel', items: tracks.sublist(3)),
      .live => ChannelPage(
        title: 'Fake Channel',
        items: [_variant(tracks.first, live: true), tracks[1]],
      ),
      .playlists => const ChannelPage(
        title: 'Fake Channel',
        collections: [_ytPlaylist],
      ),
    };
  }
}
