/// Shared callbacks, formatting and the loading/error body used by screens.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/reported_error.dart';
import 'package:tunedeck_local/src/retry_on_resume.dart';

/// Plays one RSS episode (the app owns playback).
typedef PlayEpisode = void Function(Episode episode);

/// Plays [queue] starting at [index] (the app owns playback).
typedef PlayLocal = void Function(List<LocalTrack> queue, int index);

/// Human message for any error a backend call may throw: unwraps a
/// `ParallelWaitError`, and a network Android blocked gets
/// [networkBlockedText] (`rawErrorText` keeps the verbatim error).
String errorText(Object error) => describeError(error);

/// `1:02:03` / `4:05`; empty for null.
String formatDuration(int? seconds) {
  if (seconds == null) return '';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// `2026-10-03` in local time.
String formatDate(DateTime d) {
  final l = d.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)}';
}

/// Joins the non-empty [parts] with a middle dot.
String joinMeta(List<String?> parts) => [
  for (final p in parts)
    if (p != null && p.isNotEmpty) p,
].join(' · ');

/// Spinner while [future] runs, error + Retry on failure (reported once,
/// as [where]), else [builder].
class AsyncBody<T> extends StatelessWidget {
  /// Creates the body.
  const new({
    required this.future,
    required this.builder,
    required this.onRetry,
    this.where = 'local',
    super.key,
  });

  /// The load in flight.
  final Future<T> future;

  /// Builds the loaded content.
  final Widget Function(BuildContext context, T data) builder;

  /// Restarts the load.
  final VoidCallback onRetry;

  /// The screen, recorded in the error report.
  final String where;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snap) {
      // A reload keeps showing the previous data instead of blanking the
      // screen to a spinner; only the first load (or a retry) spins.
      final waiting = snap.connectionState != ConnectionState.done;
      if (waiting && !snap.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      if (!waiting && snap.hasError) {
        final error = snap.error!;
        return ReportedError(
          error: error,
          stack: snap.stackTrace,
          where: where,
          child: ErrorRetry(
            message: errorText(error),
            onRetry: onRetry,
            copy: CopyForClaudeButton(
              error: error,
              stack: snap.stackTrace,
              where: where,
            ),
          ),
        );
      }
      return builder(context, snap.data as T);
    },
  );
}

/// A centred error message with a Retry button; the retry also runs each
/// time the app returns to the foreground.
class ErrorRetry extends StatelessWidget {
  /// Creates the error view.
  const new({
    required this.message,
    required this.onRetry,
    this.copy,
    super.key,
  });

  /// What went wrong.
  final String message;

  /// Restarts the failed action.
  final VoidCallback onRetry;

  /// "Copy for Claude", shown beside Retry.
  final Widget? copy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final view = Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: AppSpacing.xxl,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                Tooltip(
                  message: 'Retry',
                  child: OutlinedButton(
                    onPressed: onRetry,
                    child: const Icon(Icons.refresh, semanticLabel: 'Retry'),
                  ),
                ),
                ?copy,
              ],
            ),
          ],
        ),
      ),
    );
    return RetryOnResume(onResume: onRetry, child: view);
  }
}

/// A settings section heading drawn as an icon in the primary colour
/// (textgate: no heading words). [label] is spoken only.
class SectionIcon extends StatelessWidget {
  /// Creates the heading.
  const new(this.icon, {required this.semanticLabel, super.key});

  /// The section's pictogram.
  final IconData icon;

  /// Screen-reader name of the section; never painted.
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.lg,
      AppSpacing.md,
      AppSpacing.xs,
    ),
    child: Icon(
      icon,
      color: Theme.of(context).colorScheme.primary,
      semanticLabel: semanticLabel,
    ),
  );
}

/// An empty state: one large muted outlined icon, no heading or body.
class EmptyIcon extends StatelessWidget {
  /// Creates the empty state.
  const new(this.icon, {required this.semanticLabel, super.key});

  /// The pictogram of what is missing.
  final IconData icon;

  /// Screen-reader description; never painted.
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Icon(
        icon,
        size: AppSpacing.xxl * 2,
        color: Theme.of(context).colorScheme.outline,
        semanticLabel: semanticLabel,
      ),
    ),
  );
}

/// Square podcast artwork with an icon fallback (no URL or load failure).
class FeedArtwork extends StatelessWidget {
  /// Creates the artwork tile.
  const new({required this.url, super.key});

  /// Artwork URL, if the feed has one.
  final String? url;

  static const double _size = AppSpacing.xxl;

  @override
  Widget build(BuildContext context) {
    final fallback = SizedBox.square(
      dimension: _size,
      child: Icon(
        Icons.podcasts,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    final src = url;
    if (src == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Image.network(
        src,
        width: _size,
        height: _size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
