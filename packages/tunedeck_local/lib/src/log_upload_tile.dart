/// Settings: where error reports and logs are uploaded (dufs WebDAV).
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/diagnostics.dart';

/// URL, user and password of the log upload, "Test upload" and the latest
/// upload status. The password is only ever written, never shown: it lives
/// in the platform vault.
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

  String _subtitle() {
    final s = _status;
    if (s == null) {
      return _hasPassword
          ? 'Uploads on, nothing sent yet'
          : 'Off: no password set';
    }
    final t = s.time.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final verdict = s.ok ? 'Last upload OK' : 'Last upload failed';
    return '$verdict · ${two(t.hour)}:${two(t.minute)} · ${s.message}';
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    leading: const Icon(Icons.cloud_upload_outlined),
    title: const Text('Error log upload'),
    subtitle: Text(_subtitle()),
    childrenPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
    children: [
      TextField(
        controller: _url,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(labelText: 'Server URL'),
      ),
      TextField(
        controller: _user,
        decoration: const InputDecoration(labelText: 'User'),
      ),
      TextField(
        controller: _password,
        obscureText: true,
        decoration: InputDecoration(
          labelText: 'Password',
          helperText: _hasPassword ? 'Stored; leave empty to keep it' : null,
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      Wrap(
        spacing: AppSpacing.sm,
        children: [
          FilledButton(
            onPressed: _busy ? null : () => unawaited(_save()),
            child: const Text('Save'),
          ),
          OutlinedButton(
            onPressed: _busy ? null : () => unawaited(_test()),
            child: const Text('Test upload'),
          ),
          if (_hasPassword)
            TextButton(
              onPressed: _busy ? null : () => unawaited(_save(password: '')),
              child: const Text('Forget password'),
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
    ],
  );
}
