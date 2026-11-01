/// Home feed: a chip per section, the chosen one as a grid of covers.
library;

import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/home_sections.dart';

/// Shows `backend.home()` sections; tapping a cover plays its section.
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
    body: AsyncLoader<List<Section>>(
      load: backend.home,
      onLogin: onLogin,
      isEmpty: (s) => s.every((x) => x.items.isEmpty),
      emptyIcon: Icons.home_outlined,
      emptyTitle: 'Nothing here yet',
      emptyMessage: 'YouTube Music has no recommendations for you right now.',
      builder: (_, sections, _, reload) => HomeSections(
        backend: backend,
        sections: sections,
        onPlayTracks: onPlayTracks,
        onRefresh: reload,
        onLogin: onLogin,
      ),
    ),
  );
}
