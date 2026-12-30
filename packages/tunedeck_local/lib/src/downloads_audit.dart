/// `audit_downloads`: the "Re-check downloads" button and its summary line.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';

/// The result line shown after a re-check: how many were checked, then the
/// counts of those downloaded again, tagged again and found only as AI dub.
/// A count of zero is left out.
String auditSummary(AuditResult r) => [
  'Checked ${r.checked}',
  if (r.redownloaded > 0) '↻ ${r.redownloaded}',
  if (r.retagged > 0) '🏷 ${r.retagged}',
  if (r.flagged > 0) '🤖 ${r.flagged}',
].join(' · ');

/// Whether a background (launch) audit is worth a snackbar: it ran, and
/// replaced or flagged something.
bool auditWorthTelling(AuditResult r) =>
    !r.skipped && (r.redownloaded > 0 || r.flagged > 0);

/// "Re-check downloads": re-verifies every YouTube download's audio track
/// and title; a bar in the row runs meanwhile, the result is a snackbar.
class RecheckDownloadsTile extends StatefulWidget {
  /// Creates the tile.
  const new({required this.backend, super.key});

  /// The host core.
  final Backend backend;

  @override
  State<RecheckDownloadsTile> createState() => _RecheckDownloadsTileState();
}

class _RecheckDownloadsTileState extends State<RecheckDownloadsTile> {
  bool _running = false;

  Future<void> _run() async {
    setState(() => _running = true);
    try {
      final r = await widget.backend.auditDownloads();
      if (mounted) showToast(context, auditSummary(r));
    } on Object catch (e, s) {
      reportBreak(e, s, where: 'settings: re-check downloads');
      if (mounted) showError(context, 'Failed: ${errorText(e)}');
    }
    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    // Icon-only row (textgate); tapping it runs the audit.
    leading: const Icon(
      Icons.fact_check_outlined,
      semanticLabel: 'Re-check downloads',
    ),
    trailing: _running ? const AppProgress.small() : null,
    onTap: _running ? null : () => unawaited(_run()),
  );
}
