/// "Save queue as playlist": a new YouTube Music playlist from video ids.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/add_to_playlist.dart';
import 'package:tunedeck_library/src/feedback_text.dart';

/// Creates a playlist named by the user holding [videoIds] (in order, each
/// once). [skipped] = queue items with no YouTube id, mentioned in the
/// confirmation. Like "Add to playlist" it needs a login: logged out, it
/// offers [onLogin] (or just says so) and creates nothing.
Future<void> saveTracksAsPlaylist(
  BuildContext context, {
  required Backend backend,
  required List<String> videoIds,
  int skipped = 0,
  VoidCallback? onLogin,
}) async {
  final ids = videoIds.toSet().toList();
  if (ids.isEmpty) {
    showError(context, 'No YouTube tracks in the queue to save');
    return;
  }
  try {
    final auth = await backend.authStatus();
    if (!context.mounted) return;
    if (!auth.loggedIn) return await _needLogin(context, onLogin);
    final title = await askPlaylistTitle(context);
    if (title == null) return;
    final id = await backend.createPlaylist(title);
    await backend.addPlaylistItems(id, ids);
    final note = skipped == 0 ? '' : ' (skipped $skipped not on YouTube)';
    if (context.mounted) {
      showToast(context, 'Saved ${ids.length} tracks to "$title"$note');
    }
  } on BackendException catch (e, s) {
    reportBreak(e, s, where: 'save_playlist');
    if (context.mounted) showError(context, errorText(e));
  }
}

Future<void> _needLogin(BuildContext context, VoidCallback? onLogin) async {
  const message = 'Log in to YouTube Music first';
  if (onLogin == null) {
    showError(context, message);
    return;
  }
  final go = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      icon: const Icon(Icons.no_accounts, semanticLabel: message),
      actions: [
        IconButton(
          tooltip: 'Cancel',
          onPressed: () => Navigator.of(dialog).pop(false),
          icon: const Icon(Icons.close, semanticLabel: 'Cancel'),
        ),
        IconButton.filled(
          tooltip: 'Login',
          onPressed: () => Navigator.of(dialog).pop(true),
          icon: const Icon(Icons.login, semanticLabel: 'Log in'),
        ),
      ],
    ),
  );
  if (go ?? false) onLogin();
}
