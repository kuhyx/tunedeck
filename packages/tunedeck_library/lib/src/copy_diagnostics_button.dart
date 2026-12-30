/// "Copy for Claude": the redacted error report on the clipboard, ready to
/// paste into a Claude session in ~/src/tunedeck.
library;

import 'dart:async';
import 'dart:convert';

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/diagnostics.dart';

/// Builds the diagnostics report for [error] (or a plain snapshot when
/// there is none) and copies it, confirming with a toast.
class CopyDiagnosticsButton extends StatefulWidget {
  /// Creates the button.
  const new({
    this.error,
    this.stack,
    this.where = 'app',
    this.diagnostics,
    this.compact = false,
    super.key,
  });

  /// The failure on screen; null copies a plain diagnostics snapshot.
  final Object? error;

  /// Its stack, when known.
  final StackTrace? stack;

  /// Where it surfaced (`settings`, `home`, ...), recorded in the report.
  final String where;

  /// Report source; null means `Diagnostics.instance`.
  final Diagnostics? diagnostics;

  /// An icon for a crowded row: a one-word "Copy" tooltip (textgate), the
  /// label spoken only.
  final bool compact;

  @override
  State<CopyDiagnosticsButton> createState() => _CopyDiagnosticsButtonState();
}

class _CopyDiagnosticsButtonState extends State<CopyDiagnosticsButton> {
  bool _busy = false;

  Future<void> _copy() async {
    setState(() => _busy = true);
    try {
      final text = await (widget.diagnostics ?? Diagnostics.instance)
          .buildReport(
            error: widget.error,
            stack: widget.stack,
            where: widget.where,
          );
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        final kb = (utf8.encode(text).length / 1024).ceil();
        showToast(context, 'Copied: $kb KB');
      }
    } on Object catch (e) {
      if (mounted) showError(context, 'Could not build the report: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.error != null;
    final onPressed = _busy ? null : () => unawaited(_copy());
    return widget.compact
        ? IconButton(
            onPressed: onPressed,
            tooltip: 'Copy',
            icon: Icon(
              Icons.content_copy,
              semanticLabel: error ? 'Copy for Claude' : 'Copy diagnostics',
            ),
          )
        : TextButton.icon(
            onPressed: onPressed,
            icon: const Icon(Icons.content_copy),
            label: Text(error ? 'Copy' : 'Diagnostics'),
          );
  }
}
