import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/diagnostics/outbox.dart';

void main() {
  late Directory dir;
  late DateTime now;
  late Outbox box;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('outbox');
    now = DateTime.utc(2026, 10, 24, 12);
    box = Outbox(dir, clock: () => now);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('enqueue writes the file; a 2xx deletes it', () async {
    expect(await box.enqueue('d_1_aaa.md', 'aaa', 'report A'), isTrue);
    final sent = <String, String>{};
    final n = await box.flush((name, content) async {
      sent[name] = content;
      return true;
    });
    expect(n, 1);
    expect(sent, {'d_1_aaa.md': 'report A'});
    expect(await box.pending(), isEmpty);
  });

  test('a failed send keeps the report for the next retry', () async {
    await box.enqueue('d_1_aaa.md', 'aaa', 'A');
    await box.enqueue('d_2_bbb.md', 'bbb', 'B');
    var attempts = 0;
    expect(await box.flush((_, _) async => ++attempts < 0), 0);
    expect(attempts, 1, reason: 'stops at the first failure (network down)');
    expect(await box.pending(), ['d_1_aaa.md', 'd_2_bbb.md']);
    expect(await box.flush((_, _) async => true), 2);
    expect(await box.pending(), isEmpty);
  });

  test('a throwing send counts as a failure, never escapes', () async {
    await box.enqueue('d_1_aaa.md', 'aaa', 'A');
    expect(await box.flush((_, _) async => throw StateError('x')), 0);
    expect(await box.pending(), ['d_1_aaa.md']);
  });

  test('same signature is not re-queued within an hour, even after a '
      'restart', () async {
    expect(await box.enqueue('d_1_aaa.md', 'aaa', 'A'), isTrue);
    now = now.add(const Duration(minutes: 59));
    expect(await box.enqueue('d_2_aaa.md', 'aaa', 'A again'), isFalse);
    expect(await box.enqueue('d_2_bbb.md', 'bbb', 'B'), isTrue);
    final restarted = Outbox(dir, clock: () => now);
    expect(await restarted.enqueue('d_3_aaa.md', 'aaa', 'A'), isFalse);
    now = now.add(const Duration(minutes: 2));
    expect(await restarted.enqueue('d_4_aaa.md', 'aaa', 'A'), isTrue);
    expect(await restarted.pending(), [
      'd_1_aaa.md',
      'd_2_bbb.md',
      'd_4_aaa.md',
    ]);
  });

  test('the outbox keeps at most maxFiles, dropping the oldest', () async {
    final small = Outbox(dir, clock: () => now, maxFiles: 2);
    for (final s in ['a', 'b', 'c']) {
      now = now.add(const Duration(hours: 2));
      await small.enqueue('d_${s}_$s.md', s, s);
    }
    expect(await small.pending(), ['d_b_b.md', 'd_c_c.md']);
  });

  test('concurrent flushes send each report once', () async {
    await box.enqueue('d_1_aaa.md', 'aaa', 'A');
    var sends = 0;
    Future<bool> send(String _, String _) async {
      sends++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return true;
    }

    await Future.wait([box.flush(send), box.flush(send)]);
    expect(sends, 1);
  });
}
