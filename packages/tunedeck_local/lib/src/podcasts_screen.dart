/// The podcast subscriptions list.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/add_feed_sheet.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/downloads_controller.dart';
import 'package:tunedeck_local/src/feed_screen.dart';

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

  Future<void> _refreshAll() async {
    try {
      final feeds = await widget.backend.rssSubscriptions();
      await Future.wait([
        for (final f in feeds) widget.backend.rssEpisodes(f.url, refresh: true),
      ]);
    } on Object catch (e) {
      if (mounted) showError(context, 'Refresh failed: ${errorText(e)}');
    }
    if (mounted) _reload();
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Podcasts'),
      actions: [
        IconButton(
          tooltip: 'Refresh all feeds',
          icon: const Icon(Icons.refresh),
          onPressed: () => unawaited(_refreshAll()),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => unawaited(_add()),
      icon: const Icon(Icons.add),
      label: const Text('Add podcast'),
    ),
    body: AsyncBody<List<Feed>>(
      future: _subs,
      onRetry: _reload,
      builder: (context, feeds) => RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: AppSpacing.xxl * 2),
          children: [
            if (feeds.isEmpty)
              const EmptyState(
                icon: Icons.podcasts,
                title: 'No podcasts yet',
                message: 'Add one by RSS URL or search the directory.',
              ),
            for (final f in feeds)
              ListTile(
                leading: FeedArtwork(url: f.artwork),
                title: Text(f.title),
                subtitle: f.author == null ? null : Text(f.author!),
                onTap: () => unawaited(_open(f)),
              ),
          ],
        ),
      ),
    ),
  );
}
