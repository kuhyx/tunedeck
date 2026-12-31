/// One podcast's episodes.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/downloads_controller.dart';
import 'package:tunedeck_local/src/icon_confirm.dart';

/// Newest first; undated episodes go last, in feed order.
List<Episode> newestFirst(List<Episode> episodes) {
  final sorted = List.of(episodes);
  mergeSort(
    sorted,
    compare: (a, b) {
      final pa = a.published;
      final pb = b.published;
      if (pa == null) return pb == null ? 0 : 1;
      if (pb == null) return -1;
      return pb.compareTo(pa);
    },
  );
  return sorted;
}

/// Episodes of [feed]: play, download, and unsubscribe. Pops `true` after
/// unsubscribing so the caller can reload its list.
class FeedScreen extends StatefulWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.feed,
    required this.downloads,
    required this.onPlayEpisode,
    super.key,
  });

  /// The host core.
  final Backend backend;

  /// The feed shown.
  final Feed feed;

  /// Shared download tracker.
  final DownloadsController downloads;

  /// Plays an episode.
  final PlayEpisode onPlayEpisode;

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  late Future<List<Episode>> _episodes = _load();

  // A failed refetch (offline, network blocked) keeps the cached episodes
  // on screen and says so, instead of replacing them with an error.
  Future<List<Episode>> _load({bool refresh = false}) async {
    final url = widget.feed.url;
    if (refresh) {
      try {
        return newestFirst(
          await widget.backend.rssEpisodes(url, refresh: true),
        );
      } on Object catch (e, s) {
        reportBreak(e, s, where: 'podcast_feed: refresh');
        if (mounted) showError(context, 'Failed: ${errorText(e)}');
      }
    }
    return newestFirst(await widget.backend.rssEpisodes(url));
  }

  void _reload({bool refresh = false}) {
    setState(() {
      _episodes = _load(refresh: refresh);
    });
  }

  Future<void> _download(Episode e) async {
    final job = (await widget.downloads.startEpisode(e)).job;
    if (!mounted) return;
    job.state == JobState.failed
        ? showError(context, 'Download failed: ${job.error}')
        : showToast(context, 'Downloading "${e.title}"');
  }

  Future<void> _unsubscribe() async {
    // The feed title is content; the question is the red remove icon.
    final yes = await confirmDestructiveIcons(
      context,
      icon: Icons.remove_circle,
      semanticLabel: 'Unsubscribe',
      content: Text(widget.feed.title, textAlign: TextAlign.center),
    );
    if (!yes || !mounted) return;
    try {
      await widget.backend.rssUnsubscribe(widget.feed.url);
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e, s) {
      reportBreak(e, s, where: 'podcast_feed: unsubscribe');
      if (mounted) showError(context, 'Unsubscribe failed: ${errorText(e)}');
    }
  }

  Widget _tile(Episode e) => ListTile(
    title: Text(e.title),
    subtitle: Text(
      joinMeta([
        if (e.published != null) formatDate(e.published!),
        formatDuration(e.durationS),
      ]),
    ),
    onTap: () => widget.onPlayEpisode(e),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Play',
          icon: const Icon(Icons.play_arrow, semanticLabel: 'Play'),
          onPressed: () => widget.onPlayEpisode(e),
        ),
        IconButton(
          tooltip: 'Download',
          icon: const Icon(Icons.download, semanticLabel: 'Download'),
          onPressed: () => unawaited(_download(e)),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => AppPage(
    name: widget.feed.title,
    actions: [
      IconButton(
        tooltip: 'Refresh',
        icon: const Icon(Icons.refresh, semanticLabel: 'Refresh feed'),
        onPressed: () => _reload(refresh: true),
      ),
      // Here, not beside the title: a feed that fails to load must still
      // be removable.
      IconButton(
        tooltip: 'Unsubscribe',
        icon: const Icon(Icons.delete_outline, semanticLabel: 'Unsubscribe'),
        onPressed: () => unawaited(_unsubscribe()),
      ),
    ],
    body: AsyncBody<List<Episode>>(
      future: _episodes,
      onRetry: _reload,
      where: 'podcast_feed',
      builder: (context, eps) => ListView(
        padding: AppPage.room,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Text(
              widget.feed.title,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          if (eps.isEmpty)
            const EmptyIcon(Icons.podcasts, semanticLabel: 'No episodes'),
          for (final e in eps) _tile(e),
        ],
      ),
    ),
  );
}
