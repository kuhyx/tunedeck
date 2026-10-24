/// HTTP PUT to the dufs WebDAV server with Basic auth.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:tunedeck/diagnostics/upload_paths.dart';
import 'package:tunedeck_backend/diagnostics.dart';

/// Server, login and password (from the platform vault).
class UploadCredential {
  /// Creates a credential.
  const new({required this.url, required this.user, required this.password});

  /// Parses the vault's JSON; null when it is missing or malformed.
  static UploadCredential? fromJson(String? json) {
    if (json == null) return null;
    try {
      final m = jsonDecode(json) as Map<String, Object?>;
      return UploadCredential(
        url: m['url'] as String? ?? defaultUploadUrl,
        user: m['user'] as String? ?? defaultUploadUser,
        password: m['password'] as String? ?? '',
      );
    } on Object {
      return null;
    }
  }

  /// Server base URL.
  final String url;

  /// Basic-auth user.
  final String user;

  /// Basic-auth password; empty means uploads are off.
  final String password;

  /// What the vault stores.
  String toJson() =>
      jsonEncode({'url': url, 'user': user, 'password': password});
}

/// Uploads one file per call; failures come back as a status, never thrown.
class WebdavUploader {
  /// Creates the uploader over [_client].
  new(this._client, {this.timeout = const Duration(seconds: 30)});

  final http.Client _client;

  /// Per-request budget (a blocked network must not hang a flush).
  final Duration timeout;

  /// PUTs [body] at [path]; on 404/409 creates the parent collections
  /// (MKCOL, "already exists" ignored) and tries once more.
  Future<UploadStatus> put(
    UploadCredential cred,
    String path,
    String body,
  ) async {
    try {
      var code = await _put(cred, path, body);
      if (code == 404 || code == 409) {
        for (final dir in parentDirs(path)) {
          await _send(cred, 'MKCOL', dir);
        }
        code = await _put(cred, path, body);
      }
      final ok = code >= 200 && code < 300;
      return _status(ok, ok ? 'uploaded $path' : 'HTTP $code for $path');
    } on Object catch (e) {
      return _status(
        false,
        redact('upload failed: $e', secrets: [cred.password]),
      );
    }
  }

  static UploadStatus _status(bool ok, String message) =>
      UploadStatus(time: DateTime.now(), ok: ok, message: message);

  Future<int> _put(UploadCredential cred, String path, String body) =>
      _send(cred, 'PUT', path, body: body);

  Future<int> _send(
    UploadCredential cred,
    String method,
    String path, {
    String? body,
  }) async {
    final request = http.Request(method, uploadUri(cred.url, path))
      ..headers[HttpHeaders.authorizationHeader] =
          'Basic ${base64Encode(utf8.encode('${cred.user}:${cred.password}'))}';
    if (body != null) {
      request
        ..headers[HttpHeaders.contentTypeHeader] = 'text/plain; charset=utf-8'
        ..bodyBytes = utf8.encode(body);
    }
    final response = await _client.send(request).timeout(timeout);
    await response.stream.drain<void>();
    return response.statusCode;
  }
}
