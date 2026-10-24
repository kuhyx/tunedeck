import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/diagnostics/app_diagnostics.dart';
import 'package:tunedeck_backend/diagnostics.dart';

import '../support/diagnostics_rig.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final rig = DiagnosticsRig();
  setUp(rig.setUpRig);
  Future<AppDiagnostics> open() => rig.open();
  Future<void> login(AppDiagnostics d) => rig.login(d);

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
      expect(rig.requests, isEmpty);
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
      final r = rig.requests.single;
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
      // Past the in-memory burst window: the outbox's 1 h rule decides.
      rig.now = rig.now.add(const Duration(minutes: 2));
    }
    expect(rig.requests, hasLength(1));
    rig.now = rig.now.add(const Duration(hours: 1));
    d.reportError(StateError('boom 3'), null);
    await d.idle();
    expect(rig.requests, hasLength(2));
  });

  test(
    'a failed upload is retried on the next flush (resume / timer)',
    () async {
      final d = await open();
      await login(d);
      rig.status = 503;
      d.reportError(StateError('boom'), null);
      await d.idle();
      expect(await d.outbox.pending(), hasLength(1));
      expect(d.lastUpload?.ok, isFalse);
      rig.status = 201;
      await d.flushOutbox();
      expect(await d.outbox.pending(), isEmpty);
      expect(rig.requests, hasLength(2));
    },
  );

  test('log uploads carry only the lines since the previous one', () async {
    final d = await open();
    await login(d);
    d.log('first line');
    await d.uploadLogs();
    final first = utf8.decode(rig.requests.single.bodyBytes);
    expect(
      rig.requests.single.url.path,
      '/tunedeck-logs/logs/${d.deviceId}/2026-10-24/090507Z.log',
    );
    expect(first, contains('first line'));
    expect(first, contains('I python.stderr: tb'));
    await d.uploadLogs();
    expect(rig.requests, hasLength(1), reason: 'nothing new: no upload');
    rig.now = rig.now.add(const Duration(hours: 1));
    d.log('second line');
    await d.uploadLogs();
    final second = utf8.decode(rig.requests.last.bodyBytes);
    expect(second, contains('second line'));
    expect(second, isNot(contains('first line')));
  });

  test('the password is stored in the vault and redacted from logs', () async {
    final d = await open();
    await login(d);
    expect(jsonDecode(rig.platform.credential!), {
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

  test(
    'statuses stream; logcat failures and long tails in log uploads',
    () async {
      final d = await open();
      await login(d);
      final seen = <bool>[];
      final sub = d.uploadStatus.listen((s) => seen.add(s.ok));
      rig.platform.logcatAnswer = () async => [
        for (var i = 0; i < 600; i++) 'c$i',
      ];
      d.log('one');
      await d.uploadLogs();
      final body = utf8.decode(rig.requests.last.bodyBytes);
      expect(body, contains('\nc599'));
      expect(body, isNot(contains('\nc99\n')), reason: 'newest 500 only');
      rig.platform.logcatAnswer = () async => throw StateError('no logcat');
      d.log('two');
      await d.uploadLogs();
      expect(
        utf8.decode(rig.requests.last.bodyBytes),
        contains('logcat failed'),
      );
      await pumpEventQueue();
      expect(seen, [true, true]);
      await sub.cancel();
      d.dispose();
    },
  );
}
