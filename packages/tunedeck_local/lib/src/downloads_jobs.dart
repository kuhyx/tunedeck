import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/cover_tile.dart';
import 'package:tunedeck_local/src/download_job_tile.dart';
import 'package:tunedeck_local/src/downloads_controller.dart';
import 'package:tunedeck_local/src/settings_controller.dart';
import 'package:tunedeck_local/src/sponsor_settings.dart';

List<DownloadEntry> _active(DownloadsController c) => [
  for (final e in c.jobs)
    if (e.job.state != JobState.done) e,
];

/// Count of unfinished jobs (red once one failed); tap lists them.
class JobsChip extends StatelessWidget {
  /// Creates the chip; build it only while [downloads] has unfinished jobs.
  const new({required this.downloads, super.key});

  /// The shared tracker.
  final DownloadsController downloads;

  @override
  Widget build(BuildContext context) {
    final jobs = _active(downloads);
    final failed = jobs.any((e) => e.job.state == JobState.failed);
    final scheme = Theme.of(context).colorScheme;
    return ActionChip(
      key: const ValueKey('downloads-jobs'),
      // The painted label is the job count, so one word names the icon.
      tooltip: 'Downloading',
      avatar: Icon(
        failed ? Icons.error_outline : Icons.downloading,
        color: failed ? scheme.error : null,
        semanticLabel: 'In progress',
      ),
      label: Text('${jobs.length}'),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        builder: (_) => ListenableBuilder(
          listenable: downloads,
          builder: (context, _) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final e in _active(downloads))
                  DownloadJobTile(entry: e, downloads: downloads),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Downloads grid: [count] tiles from [tile], one screen per page.
class DownloadsGrid extends StatelessWidget {
  /// Creates the grid.
  const new({required this.count, required this.tile, super.key});

  /// Files shown.
  final int count;

  /// Builds file `i`.
  final Widget Function(int i) tile;

  @override
  Widget build(BuildContext context) => FitGrid(
    itemCount: count,
    labelHeight: coverLabelHeight(context),
    minSquare: 0.6,
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.sm,
      AppSpacing.md,
      0,
    ),
    itemBuilder: (_, i) => tile(i),
  );
}

/// App-bar button opening the "Download everything I play" switch.
class AutoDownloadAction extends StatelessWidget {
  /// Creates the button.
  const new({required this.settings, super.key});

  /// The app settings.
  final SettingsController settings;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Auto-download',
    icon: const Icon(
      Icons.download_for_offline_outlined,
      semanticLabel: 'Auto download',
    ),
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(child: AutoDownloadTile(settings: settings)),
    ),
  );
}
