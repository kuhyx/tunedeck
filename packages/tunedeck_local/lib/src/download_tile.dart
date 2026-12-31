import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/cover_tile.dart';
import 'package:tunedeck_local/src/query_values.dart';

IconData _icon(DownloadKind k) => switch (k) {
  DownloadKind.ytMusic => Icons.music_note,
  DownloadKind.youtube => Icons.smart_display_outlined,
  DownloadKind.podcast => Icons.podcasts,
  DownloadKind.local => Icons.audio_file_outlined,
};

/// A finished file: cover (or kind glyph) and title; a check over it when
/// selected.
class DownloadTile extends StatelessWidget {
  /// Creates the tile.
  const new({
    required this.track,
    required this.onTap,
    required this.onLongPress,
    this.selected = false,
    this.badge,
    super.key,
  });

  /// The file.
  final LocalTrack track;

  /// Whether it is selected.
  final bool selected;

  /// Leads the title (the app's "AI dub" tag), when set.
  final Widget? badge;

  /// Plays it, or toggles selection.
  final VoidCallback onTap;

  /// Starts selection / toggles.
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final fallback = iconCover(context, _icon(kindOf(track)));
    return CoverTile(
      cover: switch (track.thumbnail) {
        final String url => Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
        null => fallback,
      },
      title: track.title,
      labelHeight: coverLabelHeight(context),
      selected: selected,
      badge: badge,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// Artist · length · size · date of [track], with a delete button.
Future<void> showDownloadDetails(
  BuildContext context,
  LocalTrack track, {
  required VoidCallback onDelete,
}) => showModalBottomSheet<void>(
  context: context,
  builder: (sheet) => SafeArea(
    child: ListTile(
      title: Text(track.title),
      subtitle: Text(
        joinMeta([
          track.artist,
          formatDuration(track.durationS),
          if (track.sizeBytes case final size?) formatBytes(size),
          if (track.addedAt case final added?) formatDate(added),
        ]),
      ),
      trailing: IconButton(
        tooltip: 'Delete',
        icon: const Icon(Icons.delete_outline, semanticLabel: 'Delete'),
        onPressed: () {
          Navigator.of(sheet).pop();
          onDelete();
        },
      ),
    ),
  ),
);
