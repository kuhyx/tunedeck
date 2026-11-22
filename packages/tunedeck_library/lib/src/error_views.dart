/// Error and logged-out states shared by every screen.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/copy_diagnostics_button.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/src/icon_state.dart';
import 'package:tunedeck_library/src/reported_error.dart';
import 'package:tunedeck_library/src/retry_on_resume.dart';

/// Banner telling the user the action needs a YouTube Music login.
class LoggedOutBanner extends StatelessWidget {
  /// Creates the banner; [onLogin] opens the login screen.
  const new({
    required this.onLogin,
    this.message = 'Log in to YouTube Music to see your library.',
    super.key,
  });

  /// Called by the "Log in" button.
  final VoidCallback? onLogin;

  /// Explanation shown beside the button.
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.all(AppSpacing.md),
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Icon(
              Icons.lock_outline,
              color: scheme.onSurfaceVariant,
              semanticLabel: message,
            ),
            const Spacer(),
            IconButton.filled(
              tooltip: 'Login',
              onPressed: onLogin,
              icon: const Icon(Icons.login, semanticLabel: 'Log in'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown when the host cannot reach YouTube (desktop, by design).
class YoutubeUnavailableView extends StatelessWidget {
  /// Creates the view.
  const new({super.key});

  @override
  Widget build(BuildContext context) => const IconState(
    icon: Icons.cloud_off,
    semanticLabel: 'YouTube unavailable on this device',
  );
}

/// Maps a thrown [error] to the matching state view. A plain failure (a
/// break) is reported once, offers "Copy for Claude", and also retries by
/// itself each time the app returns to the foreground.
class BackendErrorView extends StatelessWidget {
  /// Creates the view; [onRetry] reloads, [onLogin] opens login.
  const new({
    required this.error,
    required this.onRetry,
    this.stack,
    this.onLogin,
    this.extraAction,
    super.key,
  });

  /// Whatever the load threw (verbatim: `rawErrorText` reads it).
  final Object error;

  /// Its stack, when the load kept one (the report falls back to the
  /// current one).
  final StackTrace? stack;

  /// Reload the data.
  final VoidCallback onRetry;

  /// Open the login screen (for `not_logged_in`).
  final VoidCallback? onLogin;

  /// Extra button shown next to Retry (e.g. copy the error for a report).
  final Widget? extraAction;

  @override
  Widget build(BuildContext context) {
    final e = unwrapError(error);
    if (e is BackendException) {
      if (e.code == ErrorCode.youtubeUnavailable) {
        return const YoutubeUnavailableView();
      }
      if (e.code == ErrorCode.notLoggedIn) {
        return Center(child: LoggedOutBanner(onLogin: onLogin));
      }
    }
    final offline = e is BackendException && e.code == ErrorCode.network;
    final title = offline ? 'No connection' : 'Something went wrong';
    final extra = extraAction;
    final view = Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              offline ? Icons.wifi_off : Icons.error_outline,
              size: AppSpacing.xxl,
              color: Theme.of(context).colorScheme.error,
              semanticLabel: title,
            ),
            // The error detail is spoken, never painted (textgate).
            Semantics(
              label: errorText(e),
              child: const SizedBox(height: AppSpacing.md),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                IconButton.outlined(
                  tooltip: 'Retry',
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, semanticLabel: 'Retry'),
                ),
                CopyDiagnosticsButton(
                  error: error,
                  stack: stack,
                  where: _where,
                ),
                ?extra,
              ],
            ),
          ],
        ),
      ),
    );
    return ReportedError(
      error: error,
      stack: stack,
      where: _where,
      child: RetryOnResume(onResume: onRetry, child: view),
    );
  }

  static const String _where = 'BackendErrorView';
}
