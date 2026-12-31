/// Home feed: a chip per section, the chosen one as a grid of covers.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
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
  Widget build(BuildContext context) => AppPage(
    name: 'Home',
    body: AsyncLoader<List<Section>>(
      load: backend.home,
      onLogin: onLogin,
      isEmpty: (s) => s.every((x) => x.isEmpty),
      emptyIcon: Icons.home_outlined,
      emptySemantics: 'Nothing here yet',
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
