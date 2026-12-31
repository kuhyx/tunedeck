/// The podcast subscriptions, as a one-screen grid of feed covers.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/add_feed_sheet.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/cover_tile.dart';
import 'package:tunedeck_local/src/downloads_controller.dart';
import 'package:tunedeck_local/src/feed_screen.dart';
import 'package:tunedeck_local/src/feed_tile.dart';

/// Subscribed feeds; pull-to-refresh (or the toolbar button) refetches every
/// feed's episodes.
class PodcastsScreen extends StatefulWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.downloads,
    required this.onPlayEpisode,
    super.key,
  });

  /// The host core.
  final Backend backend;

  /// Shared download tracker (episode downloads start here).
  final DownloadsController downloads;

  /// Plays an episode.
  final PlayEpisode onPlayEpisode;

  @override
  State<PodcastsScreen> createState() => _PodcastsScreenState();
}

class _PodcastsScreenState extends State<PodcastsScreen> {
  late Future<List<Feed>> _subs = widget.backend.rssSubscriptions();

  void _reload() {
    setState(() {
      _subs = widget.backend.rssSubscriptions();
    });
  }

  // Each feed refreshes on its own: one unreachable feed (or no network at
  // all) neither stops the others nor hides the cached list.
  Future<void> _refreshAll() async {
    try {
      final feeds = await widget.backend.rssSubscriptions();
      final failures = [
        for (final e in await Future.wait([
          for (final f in feeds) _refreshOne(f),
        ]))
          ?e,
      ];
      if (failures.isNotEmpty && mounted) {
        final what = failures.length == feeds.length
            ? 'Failed'
            : 'Failed ${failures.length}/${feeds.length}';
        showError(context, '$what: ${errorText(failures.first)}');
      }
      if (mounted) _reload();
    } on Object catch (e, s) {
      // The list itself could not be read: keep the one on screen.
      reportBreak(e, s, where: 'podcasts: refresh');
      if (mounted) showError(context, 'Failed: ${errorText(e)}');
    }
  }

  /// Refetches [feed]; the error, if it failed.
  Future<Object?> _refreshOne(Feed feed) async {
    try {
      await widget.backend.rssEpisodes(feed.url, refresh: true);
      return null;
    } on Object catch (e, s) {
      // One report per failed feed (its own stack), one message for all.
      reportBreak(e, s, where: 'podcasts: refresh feed');
      return e;
    }
  }

  Future<void> _add() async {
    final feed = await showAddFeedSheet(context, widget.backend);
    if (feed != null && mounted) _reload();
  }

  Future<void> _open(Feed feed) async {
    final removed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FeedScreen(
          backend: widget.backend,
          feed: feed,
          downloads: widget.downloads,
          onPlayEpisode: widget.onPlayEpisode,
        ),
      ),
    );
    if ((removed ?? false) && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => AppPage(
    name: 'Podcasts',
    // The grid never scrolls, so the buttons take the row under it instead
    // of floating over a tile.
    body: Column(
      children: [
        Expanded(
          child: AsyncBody<List<Feed>>(
            future: _subs,
            onRetry: _reload,
            where: 'podcasts',
            builder: (context, feeds) => fitRefresh(
              onRefresh: _refreshAll,
              child: feeds.isEmpty
                  ? const EmptyIcon(
                      Icons.podcasts,
                      semanticLabel: 'No podcasts yet',
                    )
                  : _grid(context, feeds),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Add',
              icon: const Icon(Icons.add, semanticLabel: 'Add podcast'),
              onPressed: () => unawaited(_add()),
            ),
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(
                Icons.refresh,
                semanticLabel: 'Refresh all feeds',
              ),
              onPressed: () => unawaited(_refreshAll()),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _grid(BuildContext context, List<Feed> feeds) {
    final label = coverLabelHeight(context);
    return FitGrid(
      itemCount: feeds.length,
      labelHeight: label,
      minSquare: 0.8,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        0,
      ),
      itemBuilder: (context, i) => FeedTile(
        key: ValueKey(feeds[i].url),
        feed: feeds[i],
        labelHeight: label,
        onOpen: () => unawaited(_open(feeds[i])),
      ),
    );
  }
}
