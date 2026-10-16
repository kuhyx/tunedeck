/// Error and logged-out states shared by every screen.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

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
            Icon(Icons.lock_outline, color: scheme.onSurfaceVariant),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: Text(message)),
            const SizedBox(width: AppSpacing.md),
            FilledButton(onPressed: onLogin, child: const Text('Log in')),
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
  Widget build(BuildContext context) => const EmptyState(
    icon: Icons.cloud_off,
    title: 'YouTube unavailable on this device',
    message:
        'This device cannot reach YouTube, so there is nothing to show '
        'here. Podcasts and local files still work.',
  );
}

/// Maps a thrown [error] to the matching state view.
class BackendErrorView extends StatelessWidget {
  /// Creates the view; [onRetry] reloads, [onLogin] opens login.
  const new({
    required this.error,
    required this.onRetry,
    this.onLogin,
    super.key,
  });

  /// Whatever the load threw.
  final Object error;

  /// Reload the data.
  final VoidCallback onRetry;

  /// Open the login screen (for `not_logged_in`).
  final VoidCallback? onLogin;

  @override
  Widget build(BuildContext context) {
    final e = error;
    if (e is BackendException) {
      if (e.code == ErrorCode.youtubeUnavailable) {
        return const YoutubeUnavailableView();
      }
      if (e.code == ErrorCode.notLoggedIn) {
        return Center(child: LoggedOutBanner(onLogin: onLogin));
      }
    }
    final text = e is BackendException ? e.message : '$e';
    final title = e is BackendException && e.code == ErrorCode.network
        ? 'No connection'
        : 'Something went wrong';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: AppSpacing.xxl,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.md),
            OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
