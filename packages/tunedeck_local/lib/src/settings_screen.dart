/// yt-dlp, account and host-capability settings.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';

/// Shown instead of every YouTube row on hosts without YouTube access.
const String youtubeDisabledText =
    'YouTube disabled on this device (blocked by design)';

typedef _Info = ({Capabilities caps, String? version, AuthStatus? auth});

/// yt-dlp version + "Update yt-dlp (master)", YouTube Music login state, and
/// a capabilities row. With `youtube_available == false` the YouTube rows are
/// replaced by [youtubeDisabledText] and the backend's YouTube methods are
/// never called.
class SettingsScreen extends StatefulWidget {
  /// Creates the screen.
  const new({required this.backend, required this.onLogin, super.key});

  /// The host core.
  final Backend backend;

  /// Runs the app's login flow; auth status is reloaded when it completes.
  final Future<void> Function() onLogin;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late Future<_Info> _info = _load();
  String? _version;
  bool _updating = false;
  String? _updateMessage;
  bool _updateFailed = false;

  Future<_Info> _load() async {
    final b = widget.backend;
    final caps = await b.capabilities();
    if (!caps.youtubeAvailable) return (caps: caps, version: null, auth: null);
    final (version, auth) = await (b.ytdlpVersion(), b.authStatus()).wait;
    _version = version;
    return (caps: caps, version: version, auth: auth);
  }

  void _reload() {
    setState(() {
      _info = _load();
    });
  }

  Future<void> _update() async {
    setState(() => _updating = true);
    try {
      final v = await widget.backend.ytdlpUpdate();
      _version = v;
      _updateMessage = 'Updated to $v';
      _updateFailed = false;
    } on Object catch (e) {
      _updateMessage = 'Update failed: ${errorText(e)}';
      _updateFailed = true;
    }
    if (mounted) setState(() => _updating = false);
  }

  Future<void> _logout() async {
    try {
      await widget.backend.authLogout();
      if (mounted) _reload();
    } on Object catch (e) {
      if (mounted) showError(context, 'Log out failed: ${errorText(e)}');
    }
  }

  Future<void> _login() async {
    try {
      await widget.onLogin();
    } on Object catch (e) {
      if (mounted) showError(context, 'Log in failed: ${errorText(e)}');
    } finally {
      // A partial login may still have stored cookies: always re-read.
      if (mounted) _reload();
    }
  }

  List<Widget> _ytdlp() {
    final scheme = Theme.of(context).colorScheme;
    final msg = _updateMessage;
    return [
      const SectionHeader('yt-dlp'),
      ListTile(
        leading: const Icon(Icons.terminal),
        title: const Text('yt-dlp version'),
        subtitle: Text(_version ?? 'Not loaded yet'),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Row(
          children: [
            // Flexible: at large text scales the label must not overflow.
            Flexible(
              child: FilledButton.tonal(
                onPressed: _updating ? null : () => unawaited(_update()),
                child: const Text('Update yt-dlp (master)'),
              ),
            ),
            if (_updating) ...[
              const SizedBox(width: AppSpacing.md),
              const SizedBox.square(
                dimension: AppSpacing.lg,
                child: CircularProgressIndicator(),
              ),
            ],
          ],
        ),
      ),
      if (msg != null)
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Text(
            msg,
            style: TextStyle(color: _updateFailed ? scheme.error : null),
          ),
        ),
    ];
  }

  List<Widget> _account(AuthStatus auth) => [
    const SectionHeader('YouTube Music account'),
    ListTile(
      leading: const Icon(Icons.account_circle),
      title: Text(
        !auth.loggedIn
            ? 'Not logged in'
            : auth.accountName == null
            ? 'Logged in'
            : 'Logged in as ${auth.accountName}',
      ),
      trailing: auth.loggedIn
          ? TextButton(
              onPressed: () => unawaited(_logout()),
              child: const Text('Log out'),
            )
          : FilledButton(
              onPressed: () => unawaited(_login()),
              child: const Text('Log in'),
            ),
    ),
  ];

  Widget _body(_Info info) {
    final yt = info.caps.youtubeAvailable;
    return ListView(
      children: [
        const SectionHeader('This device'),
        ListTile(
          leading: Icon(yt ? Icons.smart_display : Icons.block),
          title: Text(yt ? 'YouTube: available' : 'YouTube: disabled'),
          subtitle: Text(
            yt
                ? 'Music, YouTube, podcasts, downloads'
                : 'Podcasts, local files',
          ),
        ),
        if (!yt)
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text(youtubeDisabledText),
          ),
        if (yt) ..._ytdlp(),
        if (info.auth != null) ..._account(info.auth!),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: AsyncBody<_Info>(
      future: _info,
      onRetry: _reload,
      builder: (context, info) => _body(info),
    ),
  );
}
