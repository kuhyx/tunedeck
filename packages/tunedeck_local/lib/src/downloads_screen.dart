/// In-progress and finished downloads.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/downloads_controller.dart';
import 'package:tunedeck_local/src/settings_controller.dart';
import 'package:tunedeck_local/src/sponsor_settings.dart';

/// Jobs this session started (progress, or error + retry), then finished
/// files grouped Music / Podcasts. Tapping a file plays its group from there.
class DownloadsScreen extends StatefulWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.downloads,
    required this.onPlayLocal,
    this.settings,
    this.trackBadge,
    super.key,
  });

  /// A tag to lead a finished file's title with (the app's "AI dub"
  /// badge); null builds or returns none.
  final Widget? Function(LocalTrack track)? trackBadge;

  /// App settings; "Download everything I play" sits on top when set.
  final SettingsController? settings;

  /// The host core.
  final Backend backend;

  /// Shared download tracker.
  final DownloadsController downloads;

  /// Plays a queue of local files.
  final PlayLocal onPlayLocal;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  late Future<List<LocalTrack>> _files = widget.backend.downloadsList();
  late int _seenFinished = widget.downloads.finished;

  @override
  void initState() {
    super.initState();
    widget.downloads.addListener(_changed);
  }

  @override
  void dispose() {
    widget.downloads.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final finished = widget.downloads.finished;
    if (finished != _seenFinished) {
      _seenFinished = finished;
      _reload();
    } else {
      setState(() {});
    }
  }

  void _reload() {
    setState(() {
      _files = widget.backend.downloadsList();
    });
  }

  Widget _job(DownloadEntry e) {
    final job = e.job;
    final failed = job.state == JobState.failed;
    final queued = job.state == JobState.queued;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(failed ? Icons.error_outline : Icons.downloading),
      iconColor: failed ? scheme.error : null,
      title: Text(e.title),
      subtitle: failed
          ? Text(job.error ?? 'Failed', style: TextStyle(color: scheme.error))
          : Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: LinearProgressIndicator(
                value: queued ? null : job.progress,
              ),
            ),
      trailing: failed
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Retry download',
                  icon: const Icon(Icons.refresh),
                  onPressed: () => unawaited(widget.downloads.retry(e)),
                ),
                IconButton(
                  tooltip: 'Dismiss',
                  icon: const Icon(Icons.close),
                  onPressed: () => widget.downloads.dismiss(e),
                ),
              ],
            )
          : Text(queued ? 'Queued' : '${(job.progress * 100).round()}%'),
    );
  }

  List<Widget> _group(String title, List<LocalTrack> files) => [
    if (files.isNotEmpty) SectionHeader(title),
    for (var i = 0; i < files.length; i++)
      ListTile(
        leading: Icon(
          files[i].source == TrackSource.rss
              ? Icons.podcasts
              : Icons.music_note,
        ),
        title: Row(
          children: [
            ?widget.trackBadge?.call(files[i]),
            Flexible(child: Text(files[i].title)),
          ],
        ),
        subtitle: Text(
          joinMeta([files[i].artist, formatDuration(files[i].durationS)]),
        ),
        onTap: () => widget.onPlayLocal(files, i),
      ),
  ];

  Widget _list(List<LocalTrack> files) {
    final jobs = [
      for (final e in widget.downloads.jobs)
        if (e.job.state != JobState.done) e,
    ];
    final settings = widget.settings;
    final auto = settings == null ? null : AutoDownloadTile(settings: settings);
    if (jobs.isEmpty && files.isEmpty) {
      const empty = EmptyState(
        icon: Icons.download_done,
        title: 'No downloads yet',
        message: 'Downloaded songs and episodes play offline from here.',
      );
      if (auto == null) return empty;
      return Column(
        children: [
          auto,
          const Expanded(child: empty),
        ],
      );
    }
    bool isRss(LocalTrack t) => t.source == TrackSource.rss;
    return ListView(
      children: [
        ?auto,
        if (jobs.isNotEmpty) const SectionHeader('In progress'),
        for (final e in jobs) _job(e),
        ..._group('Music', [
          for (final t in files)
            if (!isRss(t)) t,
        ]),
        ..._group('Podcasts', [
          for (final t in files)
            if (isRss(t)) t,
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Downloads'),
      actions: [
        IconButton(
          tooltip: 'Refresh downloads',
          icon: const Icon(Icons.refresh),
          onPressed: _reload,
        ),
      ],
    ),
    body: AsyncBody<List<LocalTrack>>(
      future: _files,
      onRetry: _reload,
      builder: (context, files) => _list(files),
    ),
  );
}
