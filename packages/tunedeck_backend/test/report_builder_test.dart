import 'dart:convert';

import 'package:test/test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

final _created = DateTime.utc(2026, 10, 24, 9, 5, 7);

ReportInput _input({
  Object? error,
  List<String> dartLog = const [],
  List<String> logcat = const [],
  List<String> secrets = const [],
}) => ReportInput(
  created: _created,
  error: error,
  stack: error == null
      ? null
      : StackTrace.fromString('#0 f (package:tunedeck/a.dart:1:2)'),
  where: 'settings',
  appVersion: '0.1.0+42',
  gitSha: 'abc1234',
  ytdlpVersion: '2026.10.15.1',
  device: 'Google Pixel 6a, Android 16 (SDK 36)',
  snapshot: const {
    'transports': ['VPN', 'WIFI'],
    'restrict_background': 'ENABLED',
    'vpn': {'validated': true},
  },
  dartLog: dartLog,
  logcat: logcat,
  secrets: secrets,
);

void main() {
  test('starts with the one line that tells Claude what this is', () {
    final r = composeReport(_input(error: StateError('x')));
    expect(r.text.split('\n').first, reportHeadline);
    expect(
      reportHeadline,
      'tunedeck error report — paste into Claude in ~/src/tunedeck to fix',
    );
  });

  test('carries error, stack, versions, device, snapshot and both logs', () {
    final r = composeReport(
      _input(
        error: const BackendException(ErrorCode.notFound, 'gone'),
        dartLog: ['dart line 1', 'dart line 2'],
        logcat: ['python.stderr: Traceback'],
      ),
    );
    final t = r.text;
    expect(t, contains('BackendException(not_found): gone'));
    expect(t, contains('#0 f (package:tunedeck/a.dart:1:2)'));
    expect(t, contains('where: settings'));
    expect(t, contains('signature: ${r.signature}'));
    expect(t, contains('created: 2026-10-24T09:05:07Z'));
    for (final s in [
      '0.1.0+42',
      'abc1234',
      '2026.10.15.1',
      'Pixel 6a, Android 16',
      'transports: [VPN, WIFI]',
      'restrict_background: ENABLED',
      'vpn.validated: true',
      'dart line 2',
      'python.stderr: Traceback',
    ]) {
      expect(t, contains(s));
    }
    expect(r.signature, matches(RegExp(r'^[0-9a-f]{12}$')));
    expect(r.networkBlocked, isFalse);
    expect(t, isNot(contains(networkBlockedText)));
  });

  test('no error: a diagnostics snapshot without a signature', () {
    final r = composeReport(_input());
    expect(r.signature, isNull);
    expect(r.text, contains('No error: diagnostics snapshot'));
  });

  test('EACCES network failures get the classification line', () {
    final r = composeReport(
      _input(
        error: const BackendException(
          ErrorCode.network,
          "HTTPSConnectionPool(host='music.youtube.com', port=443): "
          'Failed to establish a new connection: [Errno 13] '
          'Permission denied',
        ),
      ),
    );
    expect(r.networkBlocked, isTrue);
    expect(r.text, contains(networkBlockedText));
  });

  test('keeps only the newest 500 lines of each log', () {
    final r = composeReport(
      _input(
        dartLog: [for (var i = 0; i < 700; i++) 'd$i'],
        logcat: [for (var i = 0; i < 600; i++) 'l$i'],
      ),
    );
    expect(r.text, contains('\nd699\n'));
    expect(r.text, contains('\nd200\n'));
    expect(r.text, isNot(contains('\nd199\n')));
    expect(r.text, contains('\nl100\n'));
    expect(r.text, isNot(contains('\nl99\n')));
  });

  test('the cap (UTF-8 bytes) trims the oldest log lines first', () {
    final r = composeReport(
      _input(
        error: StateError('boom'),
        dartLog: [for (var i = 0; i < 500; i++) 'dart ${'é' * 80} #$i'],
        logcat: [for (var i = 0; i < 500; i++) 'cat ${'x' * 120} #$i'],
      ),
    );
    expect(utf8.encode(r.text).length, lessThanOrEqualTo(reportCapBytes));
    expect(r.text, contains('dart ${'é' * 80} #499'));
    expect(r.text, contains('cat ${'x' * 120} #499'));
    expect(r.text, isNot(contains('dart ${'é' * 80} #0\n')));
    expect(r.text, isNot(contains('cat ${'x' * 120} #0\n')));
    expect(r.text, contains('Bad state: boom'));
    expect(r.text, contains('lines trimmed to fit'));
  });

  test('every report stays under 15 kB, whatever goes in', () {
    expect(reportCapBytes, lessThan(15000));
    final r = composeReport(
      _input(
        error: StateError('e' * 50000),
        dartLog: [for (var i = 0; i < 500; i++) 'd' * 400],
        logcat: [for (var i = 0; i < 500; i++) 'l' * 400],
      ),
    );
    expect(utf8.encode(r.text).length, lessThan(15000));
    expect(r.text, contains('## logcat'));
  });

  test('a giant error message is cut so the report still fits', () {
    final r = composeReport(_input(error: StateError('y' * 200000)));
    expect(utf8.encode(r.text).length, lessThanOrEqualTo(reportCapBytes));
    expect(r.text.split('\n').first, reportHeadline);
  });

  test('everything is redacted before it leaves the builder', () {
    final r = composeReport(
      _input(
        error: StateError('Cookie: SAPISID=s3cr3t'),
        dartLog: ['upload with pw hunter2'],
        logcat: ['visitor_data=VVV', 'search query lofi'],
        secrets: ['hunter2'],
      ),
    );
    for (final s in ['s3cr3t', 'hunter2', 'VVV']) {
      expect(r.text, isNot(contains(s)));
    }
    expect(r.text, contains('search query lofi'));
  });
}
