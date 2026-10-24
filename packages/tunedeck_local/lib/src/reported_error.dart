/// A failure on screen: reported once per error object, and "Copy for
/// Claude". Mirrors `tunedeck_library`'s `ReportedError` and
/// `CopyDiagnosticsButton` (no dependency between the two packages).
library;

import 'dart:async';
import 'dart:convert';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Shows [child] and reports [error] through `reportBreak` when it first
/// appears and again only when a different error object replaces it, never
/// per rebuild. Expected states (logged out, no YouTube) are not reported.
class ReportedError extends StatefulWidget {
  /// Creates the wrapper.
  const new({
    required this.error,
    required this.where,
    required this.child,
    this.stack,
    super.key,
  });

  /// The failure on screen.
  final Object error;

  /// Its stack, when the catch kept one.
  final StackTrace? stack;

  /// Where it surfaced, recorded in the report.
  final String where;

  /// The error view.
  final Widget child;

  @override
  State<ReportedError> createState() => _ReportedErrorState();
}

class _ReportedErrorState extends State<ReportedError> {
  @override
  void initState() {
    super.initState();
    _report();
  }

  @override
  void didUpdateWidget(ReportedError oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.error, widget.error)) _report();
  }

  void _report() =>
      reportBreak(widget.error, widget.stack, where: widget.where);

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Copies the redacted report for [error] (logs, device, build) for a
/// Claude session, confirming with a toast.
class CopyForClaudeButton extends StatefulWidget {
  /// Creates the button; [compact] is an icon with a tooltip, for a row.
  const new({
    required this.error,
    required this.where,
    this.stack,
    this.compact = false,
    super.key,
  });

  /// The failure on screen.
  final Object error;

  /// Its stack, when known.
  final StackTrace? stack;

  /// Where it surfaced, recorded in the report.
  final String where;

  /// An icon with the label as its tooltip.
  final bool compact;

  @override
  State<CopyForClaudeButton> createState() => _CopyForClaudeButtonState();
}

class _CopyForClaudeButtonState extends State<CopyForClaudeButton> {
  bool _busy = false;

  Future<void> _copy() async {
    setState(() => _busy = true);
    try {
      final text = await Diagnostics.instance.buildReport(
        error: widget.error,
        stack: widget.stack,
        where: widget.where,
      );
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        final kb = (utf8.encode(text).length / 1024).ceil();
        showToast(context, 'Copied $kb KB for Claude');
      }
    } on Object catch (e) {
      if (mounted) showError(context, 'Could not build the report: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const label = 'Copy for Claude';
    final onPressed = _busy ? null : () => unawaited(_copy());
    const icon = Icon(Icons.content_copy);
    return widget.compact
        ? IconButton(onPressed: onPressed, tooltip: label, icon: icon)
        : TextButton.icon(
            onPressed: onPressed,
            icon: icon,
            label: const Text(label),
          );
  }
}
