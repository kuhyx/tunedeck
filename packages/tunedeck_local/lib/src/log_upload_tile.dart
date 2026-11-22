/// Settings: where error reports and logs are uploaded (dufs WebDAV).
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/diagnostics.dart';

/// URL, user and password of the log upload, "Test upload" and the latest
/// upload status. The stored password is never read back (it lives in the
/// platform vault); the eye only reveals what is being typed.
class LogUploadTile extends StatefulWidget {
  /// Creates the tile.
  const new({this.diagnostics, super.key});

  /// Upload settings source; null means `Diagnostics.instance`.
  final Diagnostics? diagnostics;

  @override
  State<LogUploadTile> createState() => _LogUploadTileState();
}

class _LogUploadTileState extends State<LogUploadTile> {
  final _url = TextEditingController(text: defaultUploadUrl);
  final _user = TextEditingController(text: defaultUploadUser);
  final _password = TextEditingController();
  bool _hasPassword = false;
  bool _showPassword = false;
  bool _busy = false;
  UploadStatus? _status;
  StreamSubscription<UploadStatus>? _statuses;

  Diagnostics get _d => widget.diagnostics ?? Diagnostics.instance;

  @override
  void initState() {
    super.initState();
    _status = _d.lastUpload;
    _statuses = _d.uploadStatus.listen((s) => setState(() => _status = s));
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_statuses?.cancel());
    _url.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final c = await _d.uploadConfig();
    if (!mounted) return;
    setState(() {
      _url.text = c.url;
      _user.text = c.user;
      _hasPassword = c.hasPassword;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on Object catch (e) {
      if (mounted) showError(context, 'Log upload: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save({String? password}) => _run(() async {
    final typed = _password.text;
    await _d.saveUploadConfig(
      UploadConfig(url: _url.text.trim(), user: _user.text.trim()),
      password: password ?? (typed.isEmpty ? null : typed),
    );
    _password.clear();
    await _load();
    if (mounted) showToast(context, 'Log upload saved');
  });

  Future<void> _test() => _run(() async {
    final s = await _d.testUpload();
    if (mounted) setState(() => _status = s);
  });

  /// Upload state as an icon plus colour (textgate): off (no password),
  /// on but idle, last upload OK, last upload failed. After an upload the
  /// time and the server's own message (data) follow the icon.
  Widget _subtitle(ColorScheme scheme) {
    final s = _status;
    if (s == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: _hasPassword
            ? Icon(
                Icons.cloud_queue,
                key: const Key('upload-idle'),
                color: scheme.primary,
                semanticLabel: 'Uploads on, nothing sent yet',
              )
            : Icon(
                Icons.cloud_off,
                key: const Key('upload-off'),
                color: scheme.outline,
                semanticLabel: 'Off: no password set',
              ),
      );
    }
    final t = s.time.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return Row(
      children: [
        if (s.ok)
          Icon(
            Icons.cloud_done,
            key: const Key('upload-ok'),
            color: scheme.primary,
            semanticLabel: 'Last upload OK',
          )
        else
          Icon(
            Icons.error,
            key: const Key('upload-failed'),
            color: scheme.error,
            semanticLabel: 'Last upload failed',
          ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            '${two(t.hour)}:${two(t.minute)} · ${s.message}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    leading: const Icon(
      Icons.cloud_upload_outlined,
      semanticLabel: 'Error log upload',
    ),
    title: _subtitle(Theme.of(context).colorScheme),
    childrenPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
    children: [
      TextField(
        controller: _url,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.link, semanticLabel: 'Server URL'),
        ),
      ),
      TextField(
        controller: _user,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.person, semanticLabel: 'User'),
        ),
      ),
      TextField(
        controller: _password,
        // Shown, it is a plain text field: no visiblePassword type, no
        // autofill hint, suggestions left on (Android maps "off" to
        // VISIBLE_PASSWORD). A password-mode IME drops `adb input text`.
        obscureText: !_showPassword,
        keyboardType: TextInputType.text,
        decoration: InputDecoration(
          // A stored password shows as a filled key; empty keeps it.
          prefixIcon: Icon(
            _hasPassword ? Icons.key : Icons.password,
            semanticLabel: _hasPassword
                ? 'Password stored; leave empty to keep it'
                : 'Password',
          ),
          suffixIcon: IconButton(
            tooltip: _showPassword ? 'Hide' : 'Show',
            icon: Icon(
              _showPassword ? Icons.visibility_off : Icons.visibility,
              semanticLabel: _showPassword ? 'Hide password' : 'Show password',
            ),
            onPressed: () => setState(() => _showPassword = !_showPassword),
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      Wrap(
        spacing: AppSpacing.sm,
        children: [
          Tooltip(
            message: 'Save',
            child: FilledButton(
              onPressed: _busy ? null : () => unawaited(_save()),
              child: const Icon(Icons.check, semanticLabel: 'Save'),
            ),
          ),
          Tooltip(
            message: 'Test',
            child: OutlinedButton(
              onPressed: _busy ? null : () => unawaited(_test()),
              child: const Icon(
                Icons.cloud_upload,
                semanticLabel: 'Test upload',
              ),
            ),
          ),
          if (_hasPassword)
            Tooltip(
              message: 'Forget',
              child: TextButton(
                onPressed: _busy ? null : () => unawaited(_save(password: '')),
                child: const Icon(
                  Icons.key_off,
                  semanticLabel: 'Forget password',
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
    ],
  );
}
