import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/diagnostics/log_file.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('logfile'));
  tearDown(() => dir.deleteSync(recursive: true));

  List<String> names() =>
      dir.listSync().map((f) => f.uri.pathSegments.last).toList()..sort();

  test('one file per UTC day, appended in order', () async {
    var now = DateTime.utc(2026, 10, 24, 23, 59);
    final log = LogFile(dir, clock: () => now)
      ..append('a')
      ..append('b');
    now = DateTime.utc(2026, 10, 25, 0, 1);
    log.append('c');
    await log.flushed;
    expect(names(), ['tunedeck-2026-10-24.log', 'tunedeck-2026-10-25.log']);
    expect(
      File('${dir.path}/tunedeck-2026-10-24.log').readAsStringSync(),
      'a\nb\n',
    );
  });

  test('keeps the newest 3 days', () async {
    for (final d in ['2026-10-19', '2026-10-20', '2026-10-21', 'junk']) {
      File('${dir.path}/tunedeck-$d.log').writeAsStringSync('old\n');
    }
    final log = LogFile(dir, clock: () => DateTime.utc(2026, 10, 24))
      ..append('x');
    await log.flushed;
    expect(names(), [
      'tunedeck-2026-10-20.log',
      'tunedeck-2026-10-21.log',
      'tunedeck-2026-10-24.log',
      'tunedeck-junk.log',
    ]);
  });

  test('a write failure is swallowed', () async {
    final gone = Directory('${dir.path}/missing/nested');
    final log = LogFile(gone, clock: DateTime.now, create: false)..append('x');
    await log.flushed;
    expect(gone.existsSync(), isFalse);
  });
}
