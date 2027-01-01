/// A YouTube Music artist page: header plus one preview per shelf.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/artist_section_screen.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/channel_screen.dart';
import 'package:tunedeck_library/src/listing_view.dart';

const double _avatarRadius = 48;

/// Shows `backend.artist(artistId)`; "Show all" opens a whole shelf.
class ArtistScreen extends StatelessWidget {
  /// Creates the screen; [name] titles it until the page loads.
  const new({
    required this.backend,
    required this.artistId,
    required this.onPlayTracks,
    this.name,
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// The artist (channel) id.
  final String artistId;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Known name, spoken while the page loads.
  final String? name;

  /// Open the login screen.
  final VoidCallback? onLogin;

  @override
  Widget build(BuildContext context) => AppPage(
    name: name ?? 'Artist',
    body: AsyncLoader<ArtistPage?>(
      load: () => _load(context),
      onLogin: onLogin,
      // Collabs always comes back (empty, `more`): never "empty" as a page.
      isEmpty: (_) => false,
      emptySemantics: '',
      builder: (context, page, _, _) => page == null
          ? const SizedBox.shrink() // the channel page replaces this one
          : ListView(
              children: [
                _ArtistHeader(page),
                for (final s in page.sections)
                  if (s.more || s.items.isNotEmpty || s.collections.isNotEmpty)
                    ..._section(context, s),
              ],
            ),
    ),
  );

  /// The artist page; null once a plain YouTube channel (a UC id with no
  /// YouTube Music artist page) has been opened as a [ChannelScreen] in
  /// this route's place.
  Future<ArtistPage?> _load(BuildContext context) async {
    try {
      return await backend.artist(artistId);
    } on BackendException catch (e) {
      final channel = e.code == ErrorCode.notFound && artistId.startsWith('UC');
      if (!channel || !context.mounted) rethrow;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ChannelScreen(
            backend: backend,
            channelId: artistId,
            title: name,
            onPlayTracks: onPlayTracks,
            onLogin: onLogin,
          ),
        ),
      );
      return null;
    }
  }

  List<Widget> _section(BuildContext context, ArtistSection s) {
    final rows = ListingRows(
      backend: backend,
      listing: Listing(items: s.items, collections: s.collections),
      onPlayTracks: onPlayTracks,
      onLogin: onLogin,
    );
    return [
      SectionHeader(
        key: ValueKey('artist-section-${s.key.name}'),
        s.title,
        padding: SectionHeader.defaultPadding,
        action: s.more
            ? IconButton(
                tooltip: 'All',
                icon: const Icon(
                  Icons.chevron_right,
                  semanticLabel: 'Show all',
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ArtistSectionScreen(
                      backend: backend,
                      artistId: artistId,
                      section: s,
                      onPlayTracks: onPlayTracks,
                      onLogin: onLogin,
                    ),
                  ),
                ),
              )
            : null,
      ),
      for (var i = 0; i < rows.length; i++) rows.build(i),
    ];
  }
}

class _ArtistHeader extends StatelessWidget {
  const new(this.page);

  final ArtistPage page;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final thumb = page.thumbnail;
    final subs = page.subscribers;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Row(
        children: [
          CircleAvatar(
            radius: _avatarRadius,
            foregroundImage: thumb == null
                ? null
                : NetworkImage(coverRoute(thumb)),
            onForegroundImageError: thumb == null ? null : (_, _) {},
            child: const Icon(Icons.person, size: _avatarRadius),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(page.name, style: theme.textTheme.headlineSmall),
                if (subs != null)
                  Text(
                    '$subs subscribers',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
