/// The upload half of the Android diagnostics: the credential (kept in the
/// Kotlin Keystore vault), the outbox flush and the latest status.
library;

import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:tunedeck/diagnostics/diagnostics_channel.dart';
import 'package:tunedeck/diagnostics/outbox.dart';
import 'package:tunedeck/diagnostics/upload_paths.dart';
import 'package:tunedeck/diagnostics/webdav_uploader.dart';
import 'package:tunedeck_backend/diagnostics.dart';

/// Credential, uploads and their status; nothing here ever throws.
class UploadService {
  /// Creates the service; [onFailure] logs a failed upload.
  new({
    required this.platform,
    required this.outbox,
    required this.secrets,
    required http.Client client,
    required this._onFailure,
    required this._clock,
  }) : _uploader = WebdavUploader(client);

  /// The Kotlin side (vault).
  final DiagnosticsPlatform platform;

  /// Error reports waiting for upload.
  final Outbox outbox;

  /// The diagnostics' redaction literals; the password is added here.
  final Set<String> secrets;

  final WebdavUploader _uploader;
  final void Function(String message) _onFailure;
  final DateTime Function() _clock;
  final StreamController<UploadStatus> _status = .broadcast();
  UploadCredential? _cred;
  UploadStatus? _last;

  /// Reads the stored credential (unreadable: uploads stay off).
  Future<void> load() async {
    try {
      _set(UploadCredential.fromJson(await platform.loadCredential()));
    } on Object catch (e) {
      _onFailure('credential unreadable: $e');
    }
  }

  void _set(UploadCredential? cred) {
    _cred = cred;
    if (cred != null && cred.password.isNotEmpty) secrets.add(cred.password);
  }

  /// The credential when it has a password, else null (uploads off).
  UploadCredential? get usable =>
      (_cred?.password.isNotEmpty ?? false) ? _cred : null;

  /// The stored settings.
  UploadConfig config() => UploadConfig(
    url: _cred?.url ?? defaultUploadUrl,
    user: _cred?.user ?? defaultUploadUser,
    hasPassword: usable != null,
  );

  /// Stores [config]; a null [password] keeps the stored one.
  Future<void> save(UploadConfig config, {String? password}) async {
    final cred = UploadCredential(
      url: config.url.trim(),
      user: config.user.trim(),
      password: password ?? _cred?.password ?? '',
    );
    await platform.saveCredential(cred.toJson());
    _set(cred);
  }

  /// PUTs [body] at [path]; "no password" is a failed status, not a call.
  Future<UploadStatus> put(String path, String body) async {
    final cred = usable;
    final s = cred == null
        ? UploadStatus(
            time: _clock(),
            ok: false,
            // A log code, not UI text (textgate).
            message: 'no_upload_password',
          )
        : await _uploader.put(cred, path, body);
    _record(s);
    return s;
  }

  /// Uploads every queued error report (no credential: does nothing).
  Future<void> flushOutbox() async {
    if (usable == null) return;
    try {
      await outbox.flush(
        (name, content) async => (await put(errorReportPath(name), content)).ok,
      );
    } on Object catch (e) {
      // coverage:ignore-line -- a disk failure listing/deleting the outbox
      _onFailure('outbox flush failed: $e');
    }
  }

  void _record(UploadStatus s) {
    _last = s;
    _status.add(s);
    if (!s.ok) _onFailure(s.message);
  }

  /// The latest outcome.
  UploadStatus? get last => _last;

  /// Every outcome as it happens.
  Stream<UploadStatus> get statuses => _status.stream;

  /// Closes the status stream.
  Future<void> close() => _status.close();
}
