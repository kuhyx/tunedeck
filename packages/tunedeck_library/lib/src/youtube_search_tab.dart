/// The all-of-YouTube search tab: Videos / Channels / Playlists.
library;

import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/listing_view.dart';
import 'package:tunedeck_library/src/search_parts.dart';

/// `backend.searchYoutube(query, filter: ...)` behind filter chips; videos
/// play audio-only, channels and playlists open their pages.
class YoutubeSearchTab extends StatefulWidget {
  /// Creates the tab for the committed [query].
  const new({
    required this.backend,
    required this.query,
    required this.onPlayTracks,
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// Committed search text; empty shows the prompt.
  final String query;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Open the login screen.
  final VoidCallback? onLogin;

  @override
  State<YoutubeSearchTab> createState() => _YoutubeSearchTabState();
}

class _YoutubeSearchTabState extends State<YoutubeSearchTab> {
  YoutubeFilter _filter = YoutubeFilter.videos;

  @override
  Widget build(BuildContext context) {
    final query = widget.query;
    return Column(
      children: [
        FilterChips(
          values: YoutubeFilter.values,
          selected: _filter,
          onSelected: (f) => setState(() => _filter = f),
        ),
        Expanded(
          child: query.isEmpty
              ? const SearchPrompt()
              : AsyncLoader<Listing>(
                  key: ValueKey(('youtube', query, _filter)),
                  load: () =>
                      widget.backend.searchYoutube(query, filter: _filter),
                  onLogin: widget.onLogin,
                  isEmpty: (l) => l.items.isEmpty && l.collections.isEmpty,
                  emptyIcon: Icons.search_off,
                  emptyTitle: 'No results',
                  emptyMessage: 'Nothing found for "$query".',
                  builder: (_, listing, _, _) => ListingView(
                    rows: ListingRows(
                      backend: widget.backend,
                      listing: listing,
                      onPlayTracks: widget.onPlayTracks,
                      onLogin: widget.onLogin,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
