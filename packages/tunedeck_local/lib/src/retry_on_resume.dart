/// Failed loads that heal themselves: re-run when the app returns to the
/// foreground, and the inline error row a settings section shows.
library;

import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/reported_error.dart';

/// Shows [child] and calls [onResume] once per return to the foreground.
///
/// A load that failed while the app sat in the background (Android blocks
/// its network there) is stale the moment the user looks again. Mirrors
/// `tunedeck_library`'s widget of the same name (no dependency between the
/// two packages).
class RetryOnResume extends StatefulWidget {
  /// Creates the wrapper.
  const new({required this.onResume, required this.child, super.key});

  /// Called on every `AppLifecycleState.resumed`.
  final VoidCallback onResume;

  /// The error view.
  final Widget child;

  @override
  State<RetryOnResume> createState() => _RetryOnResumeState();
}

class _RetryOnResumeState extends State<RetryOnResume> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: () => widget.onResume());
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One section's failed load, in place: the section icon, why, "Copy for
/// Claude" and Retry (also run on the next return to the foreground). The
/// failure is reported once, as `settings: <area>`.
class SectionErrorTile extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.area,
    required this.icon,
    required this.error,
    required this.onRetry,
    this.stack,
    super.key,
  });

  /// Report key for what could not be loaded (`ytdlp_version`). Goes only
  /// into the Claude report, never on screen (textgate).
  final String area;

  /// The failed section's icon, shown in place of a heading.
  final IconData icon;

  /// What the load threw.
  final Object error;

  /// Its stack, when the load kept one.
  final StackTrace? stack;

  /// Reloads the section.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final where = 'settings: $area';
    return ReportedError(
      error: error,
      stack: stack,
      where: where,
      child: RetryOnResume(
        onResume: onRetry,
        child: ListTile(
          leading: Icon(
            Icons.error_outline,
            color: Theme.of(context).colorScheme.error,
          ),
          title: Align(alignment: Alignment.centerLeft, child: Icon(icon)),
          subtitle: Text(describeError(error)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CopyForClaudeButton(
                error: error,
                stack: stack,
                where: where,
                compact: true,
              ),
              IconButton(
                tooltip: 'Retry',
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, semanticLabel: 'Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
