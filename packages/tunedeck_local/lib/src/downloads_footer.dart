/// The Downloads footer (count + size of what is shown) and the bar that
/// replaces the toolbar while files are selected.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_local/src/delete_downloads.dart';
import 'package:tunedeck_local/src/query_values.dart';

/// `12 files · 345 MB` for the filtered list.
class DownloadsFooter extends StatelessWidget {
  /// Creates the footer.
  const new({
    required this.count,
    required this.bytes,
    this.actions = const [],
    super.key,
  });

  /// Files shown.
  final int count;

  /// Their total size on disk.
  final int bytes;

  /// Buttons for the whole page, at the end of the row.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => AppPanel(
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      // At 200% text the actions take their own line.
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${fileCount(count)} · ${formatBytes(bytes)}',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Wrap(children: actions),
          ],
        ),
      ),
    ),
  );
}

/// `N selected · size`, Select all shown, Delete selected, close.
class SelectionBar extends StatelessWidget {
  /// Creates the bar.
  const new({
    required this.count,
    required this.bytes,
    required this.onClose,
    required this.onSelectAll,
    required this.onDelete,
    this.onDetails,
    super.key,
  });

  /// [bar] drawn over [below] at its size, so nothing under them moves.
  static Widget over(Widget below, Widget bar) => Stack(
    children: [
      below,
      Positioned.fill(
        child: Builder(
          builder: (context) => AppPanel(
            child: Align(alignment: Alignment.topCenter, child: bar),
          ),
        ),
      ),
    ],
  );

  /// Selected files among those shown.
  final int count;

  /// Their total size.
  final int bytes;

  /// Leaves selection mode.
  final VoidCallback onClose;

  /// Selects every shown file.
  final VoidCallback onSelectAll;

  /// Deletes the selection; null (disabled) when nothing is selected.
  final VoidCallback? onDelete;

  /// Shows the one selected file's details; null hides the button.
  final VoidCallback? onDetails;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Deselect',
          icon: const Icon(Icons.close, semanticLabel: 'Exit selection'),
          onPressed: onClose,
        ),
        // The count alone: the selection bar around it says "selected".
        Flexible(
          child: Text(
            '$count',
            key: const Key('selected-count'),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            formatBytes(bytes),
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (onDetails != null)
          IconButton(
            tooltip: 'Details',
            icon: const Icon(Icons.info_outline, semanticLabel: 'Details'),
            onPressed: onDetails,
          ),
        IconButton(
          tooltip: 'Select-all',
          icon: const Icon(Icons.select_all, semanticLabel: 'Select all shown'),
          onPressed: onSelectAll,
        ),
        IconButton(
          tooltip: 'Delete',
          icon: const Icon(
            Icons.delete_outline,
            semanticLabel: 'Delete selected',
          ),
          onPressed: onDelete,
        ),
      ],
    ),
  );
}
