/// Opening artist and channel pages from anywhere: rows, collection hits,
/// the action sheet and (through the app) the now-playing screen.
library;

import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/artist_screen.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/channel_screen.dart';

/// Pushes the [ArtistScreen] of [artistId].
Future<void> openArtist(
  BuildContext context, {
  required Backend backend,
  required String artistId,
  required PlayTracks onPlayTracks,
  String? name,
  VoidCallback? onLogin,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => ArtistScreen(
      backend: backend,
      artistId: artistId,
      name: name,
      onPlayTracks: onPlayTracks,
      onLogin: onLogin,
    ),
  ),
);

/// Pushes the [ChannelScreen] of [channelId].
Future<void> openChannel(
  BuildContext context, {
  required Backend backend,
  required String channelId,
  required PlayTracks onPlayTracks,
  String? title,
  VoidCallback? onLogin,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => ChannelScreen(
      backend: backend,
      channelId: channelId,
      title: title,
      onPlayTracks: onPlayTracks,
      onLogin: onLogin,
    ),
  ),
);

/// Opens the artist of [track]: directly when one artist has a page, via
/// a picker sheet when several do; nothing when none does.
Future<void> goToArtist(
  BuildContext context, {
  required Backend backend,
  required Track track,
  required PlayTracks onPlayTracks,
  VoidCallback? onLogin,
}) async {
  final links = track.artistLinks;
  final picked = links.length > 1
      ? await _pickArtist(context, links)
      : links.firstOrNull;
  if (picked == null || !context.mounted) {
    return;
  }
  await openArtist(
    context,
    backend: backend,
    artistId: picked.$2,
    name: picked.$1,
    onPlayTracks: onPlayTracks,
    onLogin: onLogin,
  );
}

/// The now-playing "artist" link: the artist page when YouTube Music named
/// one, else the uploading channel, else nothing.
Future<void> openTrackArtist(
  BuildContext context, {
  required Backend backend,
  required Track track,
  required PlayTracks onPlayTracks,
  VoidCallback? onLogin,
}) async {
  final channel = track.channelId;
  if (track.artistLinks.isEmpty && channel != null) {
    return await openChannel(
      context,
      backend: backend,
      channelId: channel,
      title: track.artists.firstOrNull,
      onPlayTracks: onPlayTracks,
      onLogin: onLogin,
    );
  }
  await goToArtist(
    context,
    backend: backend,
    track: track,
    onPlayTracks: onPlayTracks,
    onLogin: onLogin,
  );
}

/// Whether [openTrackArtist] has anywhere to go for [track].
bool hasArtistLink(Track track) =>
    track.artistLinks.isNotEmpty || track.channelId != null;

Future<(String, String)?> _pickArtist(
  BuildContext context,
  List<(String, String)> links,
) => showModalBottomSheet<(String, String)>(
  context: context,
  builder: (sheet) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ListTile(title: Text('Go to artist')),
        for (final link in links)
          ListTile(
            leading: const Icon(Icons.person),
            title: Text(link.$1),
            onTap: () => Navigator.of(sheet).pop(link),
          ),
      ],
    ),
  ),
);
