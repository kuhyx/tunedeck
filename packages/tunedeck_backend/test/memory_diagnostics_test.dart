import 'dart:async';

import 'package:test/test.dart';
import 'package:tunedeck_backend/diagnostics.dart';

/// Records what the base class hands to its subclass hooks.
class _Probe extends MemoryDiagnostics {
  _Probe() : super(clock: () => DateTime.utc(2026, 10, 24, 12));

  final List<Report> reports = [];
  final List<LogLine> written = [];

  @override
  void onLine(LogLine line) => written.add(line);

  @override
  Future<void> onReport(Report report) async => reports.add(report);

  @override
  Future<Map<String, Object?>> snapshot() async => {'idle': false};

  @override
  Future<List<String>> logcat() async => ['logcat line'];

  @override
  Future<AppInfo> appInfo() async => const AppInfo(
    version: '0.1.0+7',
    gitSha: 'feed123',
    device: 'Pixel 6a, Android 16 (SDK 36)',
  );
}

void main() {
  test('LogRing keeps the newest [capacity] lines with rising seq', () {
    final ring = LogRing(capacity: 3);
    for (var i = 0; i < 5; i++) {
      ring.add(LogLevel.info, 'w', 'm$i', DateTime.utc(2026));
    }
    expect(ring.lines.map((l) => l.message), ['m2', 'm3', 'm4']);
    expect(ring.lastSeq, 5);
    expect(ring.since(3).map((l) => l.message), ['m3', 'm4']);
    expect(ring.lines.last.format(), '2026-01-01T00:00:00.000Z I w: m4');
  });

  test('log lines are redacted before they are stored or written', () {
    final d = _Probe()..secrets.add('hunter2');
    d.log('Cookie: SAPISID=x pw hunter2', where: 'test');
    expect(d.ring.lines.single.message, 'Cookie: [REDACTED]');
    d.log('pw hunter2');
    expect(d.written.last.message, 'pw [REDACTED]');
  });

  test('reportError logs the error and hands a full report on', () async {
    final d = _Probe()
      ..ytdlpVersion = (() async => '2026.10.15.1')
      ..log('before');
    d.reportError(StateError('boom'), StackTrace.current, where: 'unit');
    await pumpEventQueue();
    final r = d.reports.single;
    expect(r.signature, isNotNull);
    for (final s in [
      'Bad state: boom',
      'where: unit',
      '0.1.0+7',
      'feed123',
      '2026.10.15.1',
      'idle: false',
      'logcat line',
      'before',
    ]) {
      expect(r.text, contains(s));
    }
    expect(d.ring.lines.last.level, LogLevel.error);
  });

  test('a burst of one error builds one report per minute', () async {
    var t = DateTime.utc(2026, 10, 24, 12);
    final d = _Counting(() => t);
    for (var i = 0; i < 3; i++) {
      d.reportError(StateError('tick $i'), null);
    }
    await d.idle();
    expect(d.reports, 1);
    expect(d.ring.lines, hasLength(3), reason: 'every one is still logged');
    t = t.add(MemoryDiagnostics.reportBurst);
    d.reportError(StateError('tick 9'), null);
    await d.idle();
    expect(d.reports, 2);
  });

  test('an error whose toString throws is swallowed', () {
    expect(() => _Probe().reportError(_Evil(), null), returnsNormally);
  });

  test('a failing probe never breaks the report', () async {
    final d = _Broken();
    final text = await d.buildReport(error: StateError('x'));
    expect(text, contains('Bad state: x'));
    expect(text, contains('snapshot failed'));
  });

  test('the default instance is a no-op that still builds reports', () async {
    expect(Diagnostics.instance, isA<NoopDiagnostics>());
    Diagnostics.instance
      ..log('ignored')
      ..reportError(StateError('x'), null);
    final text = await Diagnostics.instance.buildReport();
    expect(text.split('\n').first, reportHeadline);
    final status = await Diagnostics.instance.testUpload();
    expect(status.ok, isFalse);
    expect(status.message, uploadUnavailableMark);
    final config = await Diagnostics.instance.uploadConfig();
    expect(config.url, defaultUploadUrl);
    expect(config.user, defaultUploadUser);
    expect(config.hasPassword, isFalse);
  });
}

class _Counting extends MemoryDiagnostics {
  _Counting(DateTime Function() clock) : super(clock: clock);
  int reports = 0;

  @override
  Future<void> onReport(Report report) async => reports++;
}

class _Evil {
  @override
  String toString() => throw StateError('evil');
}

class _Broken extends MemoryDiagnostics {
  _Broken() : super(probeTimeout: const Duration(milliseconds: 50));

  @override
  Future<Map<String, Object?>> snapshot() => Future.error(StateError('no'));

  // Never answers: the report must time the probe out.
  @override
  Future<List<String>> logcat() => Completer<List<String>>().future;
}
