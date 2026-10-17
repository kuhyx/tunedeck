/// Home feed: titled rows of tracks.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/track_tile.dart';

/// Shows `backend.home()` sections; tapping a row plays its section.
class HomeScreen extends StatelessWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.onPlayTracks,
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Open the login screen (shown when logged out).
  final VoidCallback? onLogin;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Home')),
    body: AsyncLoader<List<Section>>(
      load: backend.home,
      onLogin: onLogin,
      isEmpty: (s) => s.every((x) => x.items.isEmpty),
      emptyIcon: Icons.home_outlined,
      emptyTitle: 'Nothing here yet',
      emptyMessage: 'YouTube Music has no recommendations for you right now.',
      builder: (_, sections, _, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          children: [
            for (final s in sections)
              if (s.items.isNotEmpty) ...[
                SectionHeader(s.title),
                for (var i = 0; i < s.items.length; i++)
                  TrackTile(
                    key: ValueKey('${s.title}/${s.items[i].videoId}/$i'),
                    backend: backend,
                    track: s.items[i],
                    onPlay: () => onPlayTracks(s.items, i),
                    onLogin: onLogin,
                    onPlayTracks: onPlayTracks,
                  ),
              ],
          ],
        ),
      ),
    ),
  );
}
