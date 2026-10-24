/// One finished download in the Downloads list.
library;

import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/query_values.dart';

IconData _icon(DownloadKind k) => switch (k) {
  DownloadKind.ytMusic => Icons.music_note,
  DownloadKind.youtube => Icons.smart_display_outlined,
  DownloadKind.podcast => Icons.podcasts,
  DownloadKind.local => Icons.audio_file_outlined,
};

/// Title (with an optional badge), then artist · length · size · date.
/// In selection mode the leading icon is a checkbox and the delete button
/// goes away (the app bar deletes the selection).
class DownloadRow extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.track,
    required this.onTap,
    required this.onLongPress,
    required this.onDelete,
    this.selecting = false,
    this.selected = false,
    this.badge,
    super.key,
  });

  /// The file.
  final LocalTrack track;

  /// Whether the list is in selection mode.
  final bool selecting;

  /// Whether this row is selected.
  final bool selected;

  /// Leads the title (the app's "AI dub" tag), when set.
  final Widget? badge;

  /// Plays it, or toggles selection in selection mode.
  final VoidCallback onTap;

  /// Enters selection mode / toggles.
  final VoidCallback onLongPress;

  /// Asks to delete just this file.
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = track;
    final size = t.sizeBytes;
    final added = t.addedAt;
    return ListTile(
      selected: selected,
      leading: selecting
          ? Checkbox(value: selected, onChanged: (_) => onTap())
          : Icon(_icon(kindOf(t))),
      title: Row(
        children: [
          ?badge,
          Flexible(child: Text(t.title)),
        ],
      ),
      subtitle: Text(
        joinMeta([
          t.artist,
          formatDuration(t.durationS),
          if (size != null) formatBytes(size),
          if (added != null) formatDate(added),
        ]),
      ),
      trailing: selecting
          ? null
          : IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: onDelete,
            ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
