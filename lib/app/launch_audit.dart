import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

/// Calls `audit_downloads {once: true}` on every launch, in the background
/// (after the first frame, never awaited by start-up); the core owns the
/// run-once marker and answers `skipped` once it has run. A summary
/// snackbar shows only when something was re-downloaded or flagged; a
/// failure (e.g. an older core without the method) stays silent, the
/// Settings button reports errors instead.
class LaunchAudit extends StatefulWidget {
  /// Wraps [child]; put it in `MaterialApp.builder`.
  const new({required this.backend, required this.child, super.key});

  /// The core.
  final Backend backend;

  /// The app.
  final Widget child;

  @override
  State<LaunchAudit> createState() => _LaunchAuditState();
}

class _LaunchAuditState extends State<LaunchAudit> {
  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    final AuditResult result;
    try {
      result = await widget.backend.auditDownloads(once: true);
    } on Object {
      return;
    }
    if (mounted && auditWorthTelling(result)) {
      showToast(context, auditSummary(result));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
