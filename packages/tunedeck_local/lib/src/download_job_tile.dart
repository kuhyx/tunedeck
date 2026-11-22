/// An in-progress (or failed) download on the Downloads screen.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/downloads_controller.dart';

/// Progress, or the error with Retry / Dismiss.
class DownloadJobTile extends StatelessWidget {
  /// Creates the tile.
  const new({required this.entry, required this.downloads, super.key});

  /// The job.
  final DownloadEntry entry;

  /// Retries and dismissals go here.
  final DownloadsController downloads;

  @override
  Widget build(BuildContext context) {
    final job = entry.job;
    final failed = job.state == JobState.failed;
    final queued = job.state == JobState.queued;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(failed ? Icons.error_outline : Icons.downloading),
      iconColor: failed ? scheme.error : null,
      title: Text(entry.title),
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
                  tooltip: 'Retry',
                  icon: const Icon(
                    Icons.refresh,
                    semanticLabel: 'Retry download',
                  ),
                  onPressed: () => unawaited(downloads.retry(entry)),
                ),
                IconButton(
                  tooltip: 'Dismiss',
                  icon: const Icon(Icons.close, semanticLabel: 'Dismiss'),
                  onPressed: () => downloads.dismiss(entry),
                ),
              ],
            )
          : queued
          ? const Icon(Icons.hourglass_empty, semanticLabel: 'Queued')
          : Text('${(job.progress * 100).round()}%'),
    );
  }
}
