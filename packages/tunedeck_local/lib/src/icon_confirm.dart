/// A word-free destructive confirmation (textgate): design_system's
/// `confirmDestructive` paints a title, a sentence and two worded buttons.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Asks to confirm a destructive action with icons only; true on confirm.
///
/// Keeps design_system's safety defaults: Cancel (a cross) is autofocused so
/// a reflexive Return backs out, Escape and the barrier answer no, and the
/// confirm button (a red [icon]) is not the default action. [content] is
/// what will be destroyed: user data (a feed title) or numbers (a count, a
/// size), never a sentence. [semanticLabel] is spoken only.
Future<bool> confirmDestructiveIcons(
  BuildContext context, {
  required IconData icon,
  required String semanticLabel,
  Widget? content,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(dialogContext).pop(false),
      },
      child: Builder(
        builder: (context) {
          final error = Theme.of(context).colorScheme.error;
          return AlertDialog(
            icon: Icon(
              icon,
              color: error,
              size: AppSpacing.xxl,
              semanticLabel: semanticLabel,
            ),
            content: content,
            actions: [
              IconButton(
                tooltip: 'Cancel',
                autofocus: true,
                onPressed: () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close, semanticLabel: 'Cancel'),
              ),
              IconButton.filled(
                style: AppButton.filled(AppButtonTone.danger),
                tooltip: 'Confirm',
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(Icons.check, semanticLabel: 'Confirm'),
              ),
            ],
          );
        },
      ),
    ),
  );
  return confirmed ?? false;
}
