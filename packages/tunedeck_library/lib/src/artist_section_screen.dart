/// One artist shelf in full ("Show all"), loaded when opened.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/listing_view.dart';
import 'package:tunedeck_library/src/page_heading.dart';

/// Shows `backend.artistSection(artistId, section.key)`; a tapped track
/// plays the whole list.
class ArtistSectionScreen extends StatelessWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.artistId,
    required this.section,
    required this.onPlayTracks,
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// Whose shelf.
  final String artistId;

  /// Which shelf (its preview supplies the title).
  final ArtistSection section;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Open the login screen.
  final VoidCallback? onLogin;

  @override
  Widget build(BuildContext context) => AppPage(
    name: section.title,
    body: AsyncLoader<Listing>(
      load: () => backend.artistSection(artistId, section.key),
      onLogin: onLogin,
      isEmpty: (l) => l.items.isEmpty && l.collections.isEmpty,
      emptySemantics: 'Nothing here yet',
      builder: (_, listing, _, _) => ListingView(
        header: PageHeading(section.title),
        rows: ListingRows(
          backend: backend,
          listing: listing,
          onPlayTracks: onPlayTracks,
          onLogin: onLogin,
        ),
      ),
    ),
  );
}
