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

  test('an unreadable vault or a null password keeps uploads off', () async {
    rig.platform.failLoad = true;
    final d = await open();
    expect((await d.uploadConfig()).hasPassword, isFalse);
    expect(d.ring.lines.last.message, contains('credential unreadable'));
    await d.saveUploadConfig(const UploadConfig(user: 'me'));
    expect(jsonDecode(rig.platform.credential!)['password'], '');
    expect((await d.uploadConfig()).user, 'me');
  });

  test('timers and lifecycle drive the uploads', () async {
    final d = await AppDiagnostics.open(
      platform: rig.platform,
      clock: () => rig.now,
    );
    expect(d.lastUpload, isNull, reason: 'default client, nothing sent yet');
    final live = await open();
    await login(live);
    live
      ..log('before')
      ..startBackground(
        flushEvery: const Duration(milliseconds: 5),
        logsEvery: const Duration(milliseconds: 5),
      );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await live.idle();
    expect(
      rig.requests,
      hasLength(1),
      reason: 'the hourly timer uploaded logs',
    );
    final binding = TestWidgetsFlutterBinding.instance;
    live.log('paused soon');
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await live.idle();
    expect(rig.requests.length, greaterThanOrEqualTo(2));
    live.dispose();
  });

  test('testUpload: no credential is a clear rig.status, else a PUT', () async {
    final d = await open();
    final none = await d.testUpload();
    expect(none.ok, isFalse);
    expect(none.message, contains('password'));
    await login(d);
    final ok = await d.testUpload();
    expect(ok.ok, isTrue);
    expect(rig.requests.single.url.path, contains('/tunedeck-logs/logs/'));
    expect(utf8.decode(rig.requests.single.bodyBytes), contains('test upload'));
    // A background upload with nothing to send already in flight answers.
    final background = d.uploadLogs();
    final shared = await d.testUpload();
    expect(await background, isNull);
    expect(shared.ok, isTrue);
    expect(shared.message, 'nothing new to upload');
  });
}
