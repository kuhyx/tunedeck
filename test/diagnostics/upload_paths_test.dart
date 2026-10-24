import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/diagnostics/upload_paths.dart';

final _t = DateTime.utc(2026, 10, 24, 9, 5, 7, 123);

void main() {
  test('error reports: one flat dir, device_stamp_signature.md', () {
    expect(
      errorReportName('ab12cd', _t, '0123456789ab'),
      'ab12cd_20261024T090507Z_0123456789ab.md',
    );
    expect(
      errorReportPath('ab12cd_20261024T090507Z_0123456789ab.md'),
      '/tunedeck-logs/errors/ab12cd_20261024T090507Z_0123456789ab.md',
    );
  });

  test('normal logs: logs/<device>/<yyyy-mm-dd>/<HHMMSSZ>.log', () {
    expect(
      logPath('ab12cd', _t),
      '/tunedeck-logs/logs/ab12cd/2026-10-24/090507Z.log',
    );
    // Local times are converted to UTC first.
    final local = _t.toLocal();
    expect(logPath('ab12cd', local), logPath('ab12cd', _t));
  });

  test('front matter is the fixed YAML block, then the report', () {
    final text = errorReportFile(
      signature: '0123456789ab',
      created: _t,
      appVersion: '0.1.0+42',
      gitSha: 'abc1234',
      deviceId: 'ab12cd',
      report: 'tunedeck error report ...\n',
    );
    expect(
      text,
      '---\n'
      'kind: tunedeck-error-report\n'
      'signature: 0123456789ab\n'
      'created: 2026-10-24T09:05:07Z\n'
      'app_version: 0.1.0+42\n'
      'git_sha: abc1234\n'
      'device: ab12cd\n'
      '---\n'
      'tunedeck error report ...\n',
    );
  });

  test('uploadUri joins base and path, with or without slashes', () {
    expect(
      uploadUri('https://kuhy-cloud.duckdns.org', '/tunedeck-logs/x.md'),
      Uri.parse('https://kuhy-cloud.duckdns.org/tunedeck-logs/x.md'),
    );
    expect(
      uploadUri('https://h.example/dav/', '/tunedeck-logs/x.md'),
      Uri.parse('https://h.example/dav/tunedeck-logs/x.md'),
    );
  });

  test('parentDirs lists every collection above the file', () {
    expect(parentDirs('/tunedeck-logs/logs/d/2026-10-24/090507Z.log'), [
      '/tunedeck-logs/',
      '/tunedeck-logs/logs/',
      '/tunedeck-logs/logs/d/',
      '/tunedeck-logs/logs/d/2026-10-24/',
    ]);
  });
}
