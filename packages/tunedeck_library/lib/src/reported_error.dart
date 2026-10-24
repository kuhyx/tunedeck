/// Reports a failure shown on screen, once per error object.
library;

import 'package:flutter/widgets.dart';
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
