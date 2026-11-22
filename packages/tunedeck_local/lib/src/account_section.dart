/// The Settings "YouTube Music account" section: login state, log in / out.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/retry_on_resume.dart';

/// Login state with Log in / Log out. Loads on its own: when YouTube is
/// unreachable only this section shows the error (Retry, and again on the
/// next return to the foreground).
class AccountSection extends StatefulWidget {
  /// Creates the section.
  const new({required this.backend, required this.onLogin, super.key});

  /// The host core.
  final Backend backend;

  /// Runs the app's login flow; the status is re-read when it completes.
  final Future<void> Function() onLogin;

  @override
  State<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<AccountSection> {
  AuthStatus? _auth;
  Object? _error;
  StackTrace? _stack;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final auth = await widget.backend.authStatus();
      if (mounted) {
        setState(() {
          _auth = auth;
          _error = null;
        });
      }
    } on Object catch (e, s) {
      if (mounted) {
        setState(() {
          _error = e;
          _stack = s;
        });
      }
    }
  }

  Future<void> _logout() async {
    try {
      await widget.backend.authLogout();
      if (mounted) unawaited(_load());
    } on Object catch (e, s) {
      reportBreak(e, s, where: 'settings: log out');
      if (mounted) showError(context, 'Log out failed: ${errorText(e)}');
    }
  }

  Future<void> _login() async {
    try {
      await widget.onLogin();
    } on Object catch (e, s) {
      reportBreak(e, s, where: 'settings: log in');
      if (mounted) showError(context, 'Log in failed: ${errorText(e)}');
    } finally {
      // A partial login may still have stored cookies: always re-read.
      if (mounted) unawaited(_load());
    }
  }

  Widget _row() {
    if (_error case final e?) {
      return SectionErrorTile(
        area: 'login_status',
        icon: Icons.account_circle,
        error: e,
        stack: _stack,
        onRetry: _load,
      );
    }
    final auth = _auth;
    if (auth == null) {
      // Checking: the spinner says "busy" without words (textgate).
      return const ListTile(
        leading: Icon(Icons.account_circle),
        title: Align(
          alignment: Alignment.centerLeft,
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    // Logged in: filled account icon in the primary colour plus the account
    // name (user data); logged out: outlined, muted icon.
    return ListTile(
      leading: Icon(
        auth.loggedIn ? Icons.account_circle : Icons.no_accounts_outlined,
        color: auth.loggedIn ? scheme.primary : scheme.outline,
        semanticLabel: auth.loggedIn ? 'Logged in' : 'Not logged in',
      ),
      title: auth.accountName == null || !auth.loggedIn
          ? null
          : Text(auth.accountName!),
      trailing: auth.loggedIn
          ? IconButton(
              tooltip: 'Logout',
              onPressed: () => unawaited(_logout()),
              icon: const Icon(Icons.logout, semanticLabel: 'Log out'),
            )
          : IconButton.filled(
              tooltip: 'Login',
              onPressed: () => unawaited(_login()),
              icon: const Icon(Icons.login, semanticLabel: 'Log in'),
            ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SectionIcon(
        Icons.library_music,
        semanticLabel: 'YouTube Music account',
      ),
      _row(),
    ],
  );
}
