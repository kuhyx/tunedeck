import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tunedeck/diagnostics/app_diagnostics.dart';
import 'package:tunedeck/diagnostics/diagnostics_channel.dart';
import 'package:tunedeck_backend/diagnostics.dart';

class _Platform implements DiagnosticsPlatform {
  _Platform(this.filesDir);
  final String filesDir;
  String? credential;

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
  Future<List<String>> logcat(int lines) async => ['I python.stderr: tb'];

  @override
  Future<String?> loadCredential() async => credential;

  @override
  Future<void> saveCredential(String? json) async => credential = json;
}

void main() {
  late Directory dir;
  late _Platform platform;
  late List<http.Request> requests;
  late int status;
  late DateTime now;

  Future<AppDiagnostics> open() => AppDiagnostics.open(
    platform: platform,
    client: MockClient((r) async {
      requests.add(r);
      return http.Response('', status);
    }),
    clock: () => now,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('appdiag');
    platform = _Platform(dir.path);
    requests = [];
    status = 201;
    now = DateTime.utc(2026, 10, 24, 9, 5, 7);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> login(AppDiagnostics d) =>
      d.saveUploadConfig(const UploadConfig(), password: 'hunter2');

  test('device id is generated once and persisted', () async {
    final a = await open();
    final b = await open();
    expect(a.deviceId, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(b.deviceId, a.deviceId);
  });

  test(
    'no credential: the report waits in the outbox, nothing is sent',
    () async {
      final d = await open();
      d.reportError(StateError('boom'), StackTrace.current, where: 'unit');
      await d.idle();
      expect(requests, isEmpty);
      final files = await d.outbox.pending();
      expect(files.single, startsWith('${d.deviceId}_20261024T090507Z_'));
    },
  );

  test(
    'with a credential the report is PUT with front matter and removed',
    () async {
      final d = await open();
      await login(d);
      d.reportError(StateError('boom'), StackTrace.current, where: 'unit');
      await d.idle();
      final r = requests.single;
      final sig = errorSignature(StateError('boom'), StackTrace.current);
      expect(r.method, 'PUT');
      expect(r.url.path, startsWith('/tunedeck-logs/errors/${d.deviceId}_'));
      final body = utf8.decode(r.bodyBytes);
      expect(body, startsWith('---\nkind: tunedeck-error-report\n'));
      expect(body, contains('app_version: 0.1.0+42\ngit_sha: abc1234\n'));
      expect(body, contains('device: ${d.deviceId}\n---\n$reportHeadline'));
      expect(body, contains('Pixel 6a, Android 16 (SDK 36)'));
      expect(body, contains('I python.stderr: tb'));
      expect(sig, hasLength(12));
      expect(await d.outbox.pending(), isEmpty);
      expect(d.lastUpload?.ok, isTrue);
    },
  );

  test('same error twice within an hour is uploaded once', () async {
    final d = await open();
    await login(d);
    for (var i = 0; i < 2; i++) {
      d.reportError(StateError('boom $i'), null);
      await d.idle();
    }
    expect(requests, hasLength(1));
  });

  test(
    'a failed upload is retried on the next flush (resume / timer)',
    () async {
      final d = await open();
      await login(d);
      status = 503;
      d.reportError(StateError('boom'), null);
      await d.idle();
      expect(await d.outbox.pending(), hasLength(1));
      expect(d.lastUpload?.ok, isFalse);
      status = 201;
      await d.flushOutbox();
      expect(await d.outbox.pending(), isEmpty);
      expect(requests, hasLength(2));
    },
  );

  test('log uploads carry only the lines since the previous one', () async {
    final d = await open();
    await login(d);
    d.log('first line');
    await d.uploadLogs();
    final first = utf8.decode(requests.single.bodyBytes);
    expect(
      requests.single.url.path,
      '/tunedeck-logs/logs/${d.deviceId}/2026-10-24/090507Z.log',
    );
    expect(first, contains('first line'));
    expect(first, contains('I python.stderr: tb'));
    await d.uploadLogs();
    expect(requests, hasLength(1), reason: 'nothing new: no upload');
    now = now.add(const Duration(hours: 1));
    d.log('second line');
    await d.uploadLogs();
    final second = utf8.decode(requests.last.bodyBytes);
    expect(second, contains('second line'));
    expect(second, isNot(contains('first line')));
  });

  test('the password is stored in the vault and redacted from logs', () async {
    final d = await open();
    await login(d);
    expect(jsonDecode(platform.credential!), {
      'url': defaultUploadUrl,
      'user': defaultUploadUser,
      'password': 'hunter2',
    });
    expect((await d.uploadConfig()).hasPassword, isTrue);
    d.log('typed hunter2 somewhere');
    expect(d.ring.lines.last.message, isNot(contains('hunter2')));
    final reopened = await open();
    expect((await reopened.uploadConfig()).hasPassword, isTrue);
  });

  test('testUpload: no credential is a clear status, else a PUT', () async {
    final d = await open();
    final none = await d.testUpload();
    expect(none.ok, isFalse);
    expect(none.message, contains('password'));
    await login(d);
    final ok = await d.testUpload();
    expect(ok.ok, isTrue);
    expect(requests.single.url.path, contains('/tunedeck-logs/logs/'));
    expect(utf8.decode(requests.single.bodyBytes), contains('test upload'));
  });
}
