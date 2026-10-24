import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tunedeck/diagnostics/app_diagnostics.dart';
import 'package:tunedeck/diagnostics/diagnostics_channel.dart';
import 'package:tunedeck_backend/diagnostics.dart';

/// Kotlin side of diagnostics, in memory.
class FakeDiagnosticsPlatform implements DiagnosticsPlatform {
  FakeDiagnosticsPlatform(this.filesDir);
  final String filesDir;
  String? credential;
  bool failLoad = false;
  Future<List<String>> Function() logcatAnswer = () async => [
    'I python.stderr: tb',
  ];

  @override
  Future<Map<String, Object?>> info() async => {
    'files_dir': filesDir,
    'version_name': '0.1.0',
    'version_code': 42,
    'git_sha': 'abc1234',
    'manufacturer': 'Google',
    'model': 'Pixel 6a',
    'release': '16',
    'sdk_int': 36,
  };

  @override
  Future<Map<String, Object?>> snapshot() async => {'device_idle': false};

  @override
  Future<List<String>> logcat(int lines) => logcatAnswer();

  @override
  Future<String?> loadCredential() async =>
      failLoad ? throw StateError('keystore gone') : credential;

  @override
  Future<void> saveCredential(String? json) async => credential = json;
}

/// A temp files dir, a fake platform and a MockClient answering [status].
class DiagnosticsRig {
  late Directory dir;
  late FakeDiagnosticsPlatform platform;
  late List<http.Request> requests;
  late int status;
  late DateTime now;

  /// Fresh state per test (call from setUp; the dir is deleted after).
  void setUpRig() {
    dir = Directory.systemTemp.createTempSync('appdiag');
    platform = FakeDiagnosticsPlatform(dir.path);
    requests = [];
    status = 201;
    now = DateTime.utc(2026, 10, 24, 9, 5, 7);
    addTearDown(() => dir.deleteSync(recursive: true));
  }

  /// Opens diagnostics over the rig.
  Future<AppDiagnostics> open() => AppDiagnostics.open(
    platform: platform,
    client: MockClient((r) async {
      requests.add(r);
      return http.Response('', status);
    }),
    clock: () => now,
  );

  /// Stores the default config with a password.
  Future<void> login(AppDiagnostics d) =>
      d.saveUploadConfig(const UploadConfig(), password: 'hunter2');
}
