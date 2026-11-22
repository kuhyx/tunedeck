/// "Add to playlist" picker, including "New playlist".
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/feedback_text.dart';

/// Shows the picker for [track]; adds it to the chosen (or new) playlist.
Future<void> showAddToPlaylist(
  BuildContext context, {
  required Backend backend,
  required Track track,
  VoidCallback? onLogin,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => _AddToPlaylistSheet(
      backend: backend,
      track: track,
      onLogin: onLogin,
      anchor: context,
    ),
  );
}

class _AddToPlaylistSheet extends StatelessWidget {
  const new({
    required this.backend,
    required this.track,
    required this.onLogin,
    required this.anchor,
  });

  final Backend backend;
  final Track track;
  final VoidCallback? onLogin;

  /// Context of the screen that opened the sheet; outlives the sheet.
  final BuildContext anchor;

  void _say(String message, {bool error = false}) {
    if (!anchor.mounted) {
      return;
    }
    error ? showError(anchor, message) : showToast(anchor, message);
  }

  Future<void> _add(BuildContext context, String id, String name) async {
    Navigator.of(context).pop();
    try {
      await backend.addPlaylistItems(id, [track.videoId]);
      _say('Added to $name');
    } on BackendException catch (e, s) {
      reportBreak(e, s, where: 'add_to_playlist');
      _say(errorText(e), error: true);
    }
  }

  Future<void> _createAndAdd(BuildContext context) async {
    final navigator = Navigator.of(context);
    final title = await askPlaylistTitle(context);
    if (title == null) {
      return;
    }
    navigator.pop();
    try {
      final id = await backend.createPlaylist(title);
      await backend.addPlaylistItems(id, [track.videoId]);
      _say('Added to $title');
    } on BackendException catch (e, s) {
      reportBreak(e, s, where: 'add_to_playlist');
      _say(errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('Add to playlist'),
          ListTile(
            leading: const Icon(
              Icons.playlist_add,
              semanticLabel: 'New playlist',
            ),
            onTap: () => _createAndAdd(context),
          ),
          Flexible(
            child: AsyncLoader<List<Playlist>>(
              load: backend.libraryPlaylists,
              onLogin: onLogin,
              isEmpty: (l) => l.isEmpty,
              emptyIcon: Icons.queue_music,
              emptyLabel: 'No playlists yet',
              builder: (ctx, playlists, _, _) => ListView(
                shrinkWrap: true,
                children: [
                  for (final p in playlists)
                    ListTile(
                      leading: const Icon(Icons.queue_music),
                      title: Text(p.title),
                      subtitle: p.count == null ? null : Text('${p.count}'),
                      onTap: () => _add(ctx, p.id, p.title),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Asks for a new playlist's title; `null` when cancelled or blank.
Future<String?> askPlaylistTitle(BuildContext context) async {
  final title = await showDialog<String>(
    context: context,
    builder: (_) => const _NewPlaylistDialog(),
  );
  final trimmed = title?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

class _NewPlaylistDialog extends StatefulWidget {
  const new();

  @override
  State<_NewPlaylistDialog> createState() => _NewPlaylistDialogState();
}

class _NewPlaylistDialogState extends State<_NewPlaylistDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: const Icon(Icons.playlist_add, semanticLabel: 'New playlist'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      decoration: const InputDecoration(
        prefixIcon: Icon(Icons.title, semanticLabel: 'Title'),
      ),
      onSubmitted: (v) => Navigator.of(context).pop(v),
    ),
    actions: [
      IconButton(
        tooltip: 'Cancel',
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.close, semanticLabel: 'Cancel'),
      ),
      IconButton.filled(
        tooltip: 'Create',
        onPressed: () => Navigator.of(context).pop(_controller.text),
        icon: const Icon(Icons.check, semanticLabel: 'Create'),
      ),
    ],
  );
}
