/// Collections, artist pages and channel pages (DOCS-api.md shapes).
library;

import 'package:tunedeck_backend/src/music_models.dart';

/// What a [Collection] opens into, with its wire name.
enum CollectionKind {
  /// Album: tracks (`browse`).
  album('album'),

  /// YouTube Music artist (`artist`).
  artist('artist'),

  /// YouTube Music playlist: tracks (`browse`).
  playlist('playlist'),

  /// YouTube Music podcast: episodes (`browse`).
  podcast('podcast'),

  /// YouTube channel (`channel`).
  channel('channel'),

  /// Plain YouTube playlist: every video (`browse`).
  ytPlaylist('yt_playlist');

  new(this.wire);

  /// Wire name.
  final String wire;

  /// Display name ("YouTube playlist").
  String get label => this == ytPlaylist ? 'YouTube playlist' : wire;

  /// Maps a wire name.
  static CollectionKind parse(String wire) => tryParse(wire)!;

  /// Maps a wire name; `null` for a kind this build does not know.
  static CollectionKind? tryParse(Object? wire) =>
      values.where((k) => k.wire == wire).firstOrNull;
}

/// A non-song hit: an album, artist, playlist, podcast or channel.
class Collection {
  /// Creates a collection.
  const new({
    required this.browseId,
    required this.kind,
    required this.title,
    this.subtitle,
    this.thumbnail,
  });

  /// Parses the contract's Collection shape.
  factory fromJson(Json j) => Collection(
    browseId: j['browse_id']! as String,
    kind: CollectionKind.parse(j['kind']! as String),
    title: j['title']! as String,
    subtitle: j['subtitle'] as String?,
    thumbnail: j['thumbnail'] as String?,
  );

  /// Browse / artist / channel id.
  final String browseId;

  /// Kind.
  final CollectionKind kind;

  /// Display title.
  final String title;

  /// Artist / author line.
  final String? subtitle;

  /// Thumbnail URL.
  final String? thumbnail;

  /// Parses a JSON list of collections, dropping unknown kinds.
  static List<Collection> listFrom(Object? v) => [
    for (final j in (v as List<Object?>? ?? const []).cast<Json>())
      if (CollectionKind.tryParse(j['kind']) != null) Collection.fromJson(j),
  ];
}

/// One shelf of an artist page; the names are the wire keys.
enum ArtistSectionKey {
  /// Every song.
  songs,

  /// Albums.
  albums,

  /// Singles & EPs.
  singles,

  /// Videos.
  videos,

  /// Featured playlists.
  playlists,

  /// Fans also like (artists).
  related,

  /// Tracks crediting the artist with someone else.
  collabs,
}

/// `channel` tab.
enum ChannelTab {
  /// Uploads, newest first.
  videos,

  /// Streams, live-now first.
  live,

  /// The channel's playlists.
  playlists,
}

/// Tracks plus collections: `artist_section` / `search_youtube` results.
class Listing {
  /// Creates a listing.
  const new({this.items = const [], this.collections = const []});

  /// Parses `{items, collections}`.
  factory fromJson(Json j) => Listing(
    items: Track.listFrom(j['items']),
    collections: Collection.listFrom(j['collections']),
  );

  /// Playable rows.
  final List<Track> items;

  /// Openable rows.
  final List<Collection> collections;
}

/// A shelf preview on an [ArtistPage].
class ArtistSection {
  /// Creates a section.
  const new({
    required this.key,
    required this.title,
    this.items = const [],
    this.collections = const [],
    this.more = false,
  });

  /// Parses the contract's ArtistSection shape.
  factory fromJson(Json j) => ArtistSection(
    key: ArtistSectionKey.values.byName(j['key']! as String),
    title: j['title']! as String,
    items: Track.listFrom(j['items']),
    collections: Collection.listFrom(j['collections']),
    more: j['more'] as bool? ?? false,
  );

  /// Which shelf.
  final ArtistSectionKey key;

  /// Shelf title.
  final String title;

  /// Preview tracks (songs, videos, collabs).
  final List<Track> items;

  /// Preview collections (albums, singles, playlists, related).
  final List<Collection> collections;

  /// `artist_section` has a longer list than this preview.
  final bool more;
}

/// A YouTube Music artist page.
class ArtistPage {
  /// Creates a page.
  const new({
    required this.id,
    required this.name,
    this.thumbnail,
    this.subscribers,
    this.sections = const [],
  });

  /// Parses the contract's ArtistPage shape.
  factory fromJson(Json j) => ArtistPage(
    id: j['id']! as String,
    name: j['name']! as String,
    thumbnail: j['thumbnail'] as String?,
    subscribers: j['subscribers']?.toString(),
    // A shelf key this build does not know is skipped, not fatal.
    sections: [
      for (final raw
          in (j['sections'] as List<Object?>? ?? const []).cast<Json>())
        if (ArtistSectionKey.values.asNameMap().containsKey(raw['key']))
          ArtistSection.fromJson(raw),
    ],
  );

  /// Artist (channel) id.
  final String id;

  /// Artist name.
  final String name;

  /// Picture URL.
  final String? thumbnail;

  /// Raw subscriber count as YouTube Music words it ("3.86M").
  final String? subscribers;

  /// Shelves in page order.
  final List<ArtistSection> sections;
}

/// One page of one channel tab.
class ChannelPage {
  /// Creates a page.
  const new({
    required this.title,
    this.items = const [],
    this.collections = const [],
    this.nextPage,
  });

  /// Parses the `channel` result.
  factory fromJson(Json j) => ChannelPage(
    title: j['title'] as String? ?? '',
    items: Track.listFrom(j['items']),
    collections: Collection.listFrom(j['collections']),
    nextPage: j['next_page'] as int?,
  );

  /// Channel name; empty when the channel has no such tab.
  final String title;

  /// Videos / streams (videos and live tabs).
  final List<Track> items;

  /// `yt_playlist` collections (playlists tab).
  final List<Collection> collections;

  /// Pass as `page` for more; `null` on the last page.
  final int? nextPage;
}
