/// In-app Google login that hands the cookies to the backend.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/cookie_reader.dart';
import 'package:tunedeck_library/src/error_views.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/src/google_web_view.dart';

/// Where the WebView starts.
final Uri loginStartUrl = Uri.parse(
  'https://accounts.google.com/ServiceLogin'
  '?continue=https://music.youtube.com',
);

const String _musicHost = 'music.youtube.com';

enum _Phase { signingIn, saving, success, failed }

/// Hosts the Google sign-in page; on reaching music.youtube.com it reads the
/// cookies via [cookieReader] and calls `backend.authSetCookies`.
class LoginScreen extends StatefulWidget {
  /// Creates the screen. [webViewBuilder] defaults to the real WebView.
  const new({
    required this.backend,
    required this.cookieReader,
    this.onLoggedIn,
    this.webViewBuilder = googleWebView,
    super.key,
  });

  /// Receives the captured cookies.
  final Backend backend;

  /// Reads the WebView cookie jar (native, supplied by the app).
  final CookieReader cookieReader;

  /// Called once the backend confirms the login.
  final ValueChanged<AuthStatus>? onLoggedIn;

  /// Builds the WebView; replace in tests.
  final LoginWebViewBuilder webViewBuilder;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  _Phase _phase = _Phase.signingIn;
  String _message = '';
  var _unavailable = false;

  void _onUrl(Uri url) {
    if (_phase == _Phase.signingIn && url.host == _musicHost) {
      unawaited(_capture());
    }
  }

  Future<void> _capture() async {
    setState(() => _phase = _Phase.saving);
    try {
      final cookies = await widget.cookieReader.cookiesFor(
        'https://$_musicHost',
      );
      if (cookies == null || cookies.isEmpty) {
        return _fail(spoken: 'No cookies were found after signing in.');
      }
      final status = await widget.backend.authSetCookies(cookies);
      if (!mounted) {
        return;
      }
      if (!status.loggedIn) {
        return _fail(
          spoken: 'YouTube Music did not accept the login. Try again.',
        );
      }
      setState(() {
        _phase = _Phase.success;
        _message = status.accountName ?? '';
      });
      widget.onLoggedIn?.call(status);
    } on BackendException catch (e, s) {
      reportBreak(e, s, where: 'login');
      _unavailable = e.code == ErrorCode.youtubeUnavailable;
      _fail(spoken: errorText(e));
    }
  }

  void _fail({required String spoken}) {
    if (mounted) {
      setState(() {
        _phase = _Phase.failed;
        _message = spoken;
      });
    }
  }

  Widget _overlay(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: switch (_phase) {
        _Phase.saving => const Center(child: AppProgress()),
        _Phase.success => _panel(
          Icons.check_circle,
          scheme.primary,
          spoken: _message.isEmpty ? 'Logged in' : 'Logged in as $_message',
          IconButton.filled(
            tooltip: 'Done',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.check, semanticLabel: 'Done'),
          ),
          // The account name is the user's own data, so it stays painted.
          shown: _message.isEmpty ? null : _message,
        ),
        _ => _panel(
          Icons.error_outline,
          scheme.error,
          spoken: 'Login failed: $_message',
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              IconButton.filled(
                tooltip: 'Retry',
                onPressed: _capture,
                icon: const Icon(Icons.refresh, semanticLabel: 'Try again'),
              ),
              IconButton(
                tooltip: 'Back',
                onPressed: () => setState(() => _phase = _Phase.signingIn),
                icon: const Icon(
                  Icons.arrow_back,
                  semanticLabel: 'Back to sign-in',
                ),
              ),
            ],
          ),
        ),
      },
    );
  }

  /// [spoken] is read by screen readers only; [shown] (user data) is painted.
  Widget _panel(
    IconData icon,
    Color color,
    Widget action, {
    required String spoken,
    String? shown,
  }) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: AppSpacing.xxl, color: color, semanticLabel: spoken),
          if (shown != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(shown, textAlign: TextAlign.center),
          ],
          const SizedBox(height: AppSpacing.md),
          action,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Icon(Icons.login, semanticLabel: 'Log in to YouTube Music'),
    ),
    body: _unavailable
        ? const YoutubeUnavailableView()
        : Stack(
            children: [
              Positioned.fill(
                child: widget.webViewBuilder(context, loginStartUrl, _onUrl),
              ),
              if (_phase != _Phase.signingIn)
                Positioned.fill(child: _overlay(context)),
            ],
          ),
  );
}
