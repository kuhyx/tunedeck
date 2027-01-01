/// Google login in a window of its own, for hosts without a WebView (the PC).
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/feedback_text.dart';

/// Opens the sign-in window and tells when the sign-in is done.
abstract interface class WindowSignIn {
  /// Shows Google's sign-in page in its own window.
  Future<void> open();

  /// Whether the sign-in is done; the host keeps the cookies to itself.
  Future<AuthStatus> poll();
}

/// Opens the window, then waits for the sign-in and closes itself (`true`).
class WindowLoginScreen extends StatefulWidget {
  /// Creates the screen; asks [signIn] again every [interval].
  const new({
    required this.signIn,
    this.interval = const Duration(seconds: 2),
    super.key,
  });

  /// The host's sign-in window.
  final WindowSignIn signIn;

  /// Time between two polls.
  final Duration interval;

  @override
  State<WindowLoginScreen> createState() => _WindowLoginScreenState();
}

class _WindowLoginScreenState extends State<WindowLoginScreen> {
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      await widget.signIn.open();
      while (mounted) {
        if ((await widget.signIn.poll()).loggedIn) {
          if (mounted) Navigator.of(context).pop(true);
          return;
        }
        await Future<void>.delayed(widget.interval);
      }
    } on BackendException catch (e, s) {
      reportBreak(e, s, where: 'login');
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  void _retry() {
    setState(() => _error = null);
    unawaited(_run());
  }

  @override
  Widget build(BuildContext context) => AppPage(
    name: 'Log in to YouTube Music',
    body: Center(
      child: switch (_error) {
        null => const AppProgress(),
        final error => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: AppSpacing.xxl,
              color: Theme.of(context).colorScheme.error,
              semanticLabel: 'Login failed: $error',
            ),
            const SizedBox(height: AppSpacing.md),
            IconButton.filled(
              tooltip: 'Retry',
              onPressed: _retry,
              icon: const Icon(Icons.refresh, semanticLabel: 'Try again'),
            ),
          ],
        ),
      },
    ),
  );
}
