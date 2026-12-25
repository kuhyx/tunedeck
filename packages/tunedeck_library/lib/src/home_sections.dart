/// Home body: a chip per section and the chosen section as a fitted grid.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/collection_screen.dart';
import 'package:tunedeck_library/src/home_tile.dart';
import 'package:tunedeck_library/src/track_actions.dart';

/// Section chips over a [FitGrid] of the selected section's tracks.
///
/// Never scrolls vertically; the pull-to-refresh scrollable is exactly one
/// viewport tall.
class HomeSections extends StatefulWidget {
  /// Creates the body for [sections] (empty ones are skipped).
  const new({
    required this.backend,
    required this.sections,
    required this.onPlayTracks,
    required this.onRefresh,
    this.onLogin,
    super.key,
  });

  /// Backend used by the action sheet.
  final Backend backend;

  /// The home feed.
  final List<Section> sections;

  /// Start playback of a whole section at an index.
  final PlayTracks onPlayTracks;

  /// Pull-to-refresh handler.
  final Future<void> Function() onRefresh;

  /// Opens login from the action sheet.
  final VoidCallback? onLogin;

  @override
  State<HomeSections> createState() => _HomeSectionsState();
}

class _HomeSectionsState extends State<HomeSections> {
  String? _title;

  @override
  Widget build(BuildContext context) {
    final sections = [
      for (final s in widget.sections)
        if (!s.isEmpty) s,
    ];
    final selected = sections.firstWhere(
      (s) => s.title == _title,
      orElse: () => sections.first,
    );
    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              spacing: AppSpacing.sm,
              children: [
                for (final s in sections)
                  ChoiceChip(
                    label: Text(s.title),
                    selected: identical(s, selected),
                    onSelected: (_) => setState(() => _title = s.title),
                  ),
              ],
            ),
          ),
        ),
        Expanded(child: _refreshable(selected, homeLabelHeight(context))),
      ],
    );
  }

  Widget _collectionTile(
    BuildContext context,
    Collection collection,
    double labelHeight,
  ) => HomeCollectionTile(
    key: ValueKey('${collection.kind.name}/${collection.browseId}'),
    collection: collection,
    labelHeight: labelHeight,
    onOpen: () => openCollection(
      context,
      backend: widget.backend,
      collection: collection,
      onPlayTracks: widget.onPlayTracks,
      onLogin: widget.onLogin,
    ),
  );

  Widget _refreshable(Section section, double labelHeight) => RefreshIndicator(
    onRefresh: widget.onRefresh,
    child: LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: SizedBox(
          height: box.maxHeight,
          child: FitGrid(
            key: ValueKey(section.title),
            itemCount: section.items.length + section.collections.length,
            labelHeight: labelHeight,
            // Lower adds a row on some screens and covers get too narrow for
            // their two-line titles.
            minSquare: 0.85,
            itemBuilder: (context, i) => i >= section.items.length
                ? _collectionTile(
                    context,
                    section.collections[i - section.items.length],
                    labelHeight,
                  )
                : HomeTile(
                    key: ValueKey(
                      '${section.title}/${section.items[i].videoId}/$i',
                    ),
                    track: section.items[i],
                    onPlay: () => widget.onPlayTracks(section.items, i),
                    labelHeight: labelHeight,
                    onActions: () => showTrackActions(
                      context,
                      backend: widget.backend,
                      track: section.items[i],
                      onPlay: () => widget.onPlayTracks(section.items, i),
                      onLogin: widget.onLogin,
                      onPlayTracks: widget.onPlayTracks,
                      showLike: true,
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}
