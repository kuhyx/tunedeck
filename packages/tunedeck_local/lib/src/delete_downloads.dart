/// Deleting downloads: one confirmation (count + space), then `delete_local`.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/icon_confirm.dart';
import 'package:tunedeck_local/src/query_values.dart';

/// `1 file` / `3 files`.
String fileCount(int n) => n == 1 ? '1 file' : '$n files';

/// Sum of the known on-disk sizes of [files].
int totalBytes(Iterable<LocalTrack> files) =>
    files.fold(0, (sum, f) => sum + (f.sizeBytes ?? 0));

/// Asks once, then deletes [files]; true when the core deleted them. A
/// toast reports what was freed (shared copies included), a failure is
/// shown and returns false.
Future<bool> deleteDownloads(
  BuildContext context,
  Backend backend,
  List<LocalTrack> files,
) async {
  if (files.isEmpty) return false;
  // Numbers only: how many files and how much space (textgate). The size is
  // the app-storage files only: whether a shared copy exists (Android 10+,
  // exported, not deleted by the user) is known after the delete, so the
  // toast reports the real total.
  final ok = await confirmDestructiveIcons(
    context,
    icon: Icons.delete_forever,
    semanticLabel: 'Delete ${fileCount(files.length)}',
    // Read in the dialog's own context: the style follows its theme.
    content: Builder(
      builder: (context) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${files.length}',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(width: AppSpacing.md),
          Text(formatBytes(totalBytes(files))),
        ],
      ),
    ),
  );
  if (!ok || !context.mounted) return false;
  try {
    final r = await backend.deleteLocal([for (final f in files) f.path]);
    if (context.mounted) {
      showToast(
        context,
        'Deleted: ${r.deleted} · ${formatBytes(r.freedBytes)}',
      );
    }
    return true;
  } on Object catch (e, s) {
    reportBreak(e, s, where: 'downloads: delete');
    if (context.mounted) showError(context, 'Delete failed: ${errorText(e)}');
    return false;
  }
}
