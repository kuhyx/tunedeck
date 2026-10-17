import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/stream_prefetcher.dart';

import 'support/scripted_backend.dart';

void main() {
  late _Backend backend;
  late DateTime now;
  late Set<String> local;
  late StreamPrefetcher pf;

  Track track(int i) => Track(videoId: 'v$i', title: 'T$i', artists: const []);

  setUp(() {
    backend = _Backend();
    now = DateTime(2026, 10, 17, 12);
    local = {};
    pf = StreamPrefetcher(
      backend,
      (t) async => local.contains(t.videoId),
      now: () => now,
      debounce: Duration.zero,
    );
  });

  tearDown(() => pf.dispose());

  test('a batch of shown rows warms the first three, fast path only', () async {
    for (var i = 0; i < 6; i++) {
      pf.hint(track(i));
    }
    await pumpEventQueue();
    expect(backend.extracted, ['v0', 'v1', 'v2']);
    expect(backend.extractModes.toSet(), {ExtractMode.fast});
  });

  test('a later batch replaces the earlier one; repeats are free', () async {
    pf.hint(track(0));
    pf.hint(track(0));
    await pumpEventQueue();
    pf.hint(track(0));
    pf.hint(track(1));
    await pumpEventQueue();
    expect(backend.extracted, ['v0', 'v1']);
    expect(pf.has('v0'), isTrue);
  });

  test('at most two extractions run at once', () async {
    final gate = Completer<void>();
    backend.extractGate = gate.future;
    for (var i = 0; i < 3; i++) {
      pf.hint(track(i));
    }
    await pumpEventQueue();
    expect(backend.extracted, ['v0', 'v1']);
    gate.complete();
    await pumpEventQueue();
    expect(backend.extracted, ['v0', 'v1', 'v2']);
  });

  test('downloaded tracks and a failing local lookup are handled', () async {
    local.add('v0');
    pf.hint(track(0));
    await pumpEventQueue();
    expect(backend.extracted, isEmpty);
    final broken = StreamPrefetcher(
      backend,
      (_) async => throw StateError('index'),
      now: () => now,
      debounce: Duration.zero,
    )..hint(track(1));
    await pumpEventQueue();
    expect(backend.extracted, ['v1']);
    broken.dispose();
  });

  test(
    'a rate-limit error pauses every speculative start for minutes',
    () async {
      backend.extractFailures.add(
        const BackendException(
          ErrorCode.extractFailed,
          'rate limited (HTTP 429)',
        ),
      );
      pf.hint(track(0));
      await pumpEventQueue();
      expect(pf.paused, isTrue);
      pf
        ..hint(track(1))
        ..request('v9');
      await pumpEventQueue();
      expect(backend.extracted, ['v0']);
      now = now.add(const Duration(minutes: 4));
      expect(pf.paused, isTrue);
      now = now.add(const Duration(minutes: 2));
      expect(pf.paused, isFalse);
      pf.hint(track(1));
      await pumpEventQueue();
      expect(backend.extracted, ['v0', 'v1']);
    },
  );

  test('a bot check from a user-initiated extraction pauses too', () {
    pf.noteFailure(Exception('Sign in to confirm you are not a bot'));
    expect(pf.paused, isTrue);
    now = now.add(const Duration(minutes: 6));
    expect(pf.paused, isFalse);
    // An age gate hits one video, not the whole session.
    pf.noteFailure(Exception('Sign in to confirm your age'));
    pf.noteFailure(Exception('HTTP 404'));
    expect(pf.paused, isFalse);
  });

  test('an ordinary failure is not retried for ten minutes', () async {
    backend.extractFailures.add(
      const BackendException(ErrorCode.extractFailed, 'Video unavailable'),
    );
    pf.hint(track(0));
    await pumpEventQueue();
    expect(pf.paused, isFalse);
    pf.hint(track(0));
    await pumpEventQueue();
    expect(backend.extracted, ['v0']);
    now = now.add(const Duration(minutes: 11));
    pf.hint(track(0));
    await pumpEventQueue();
    expect(backend.extracted, ['v0', 'v0']);
  });

  test('row hints are budgeted per window', () async {
    for (var i = 0; i < StreamPrefetcher.hintBudget; i++) {
      pf.hint(track(100 + i));
      await pumpEventQueue();
      pf.take('v${100 + i}'); // consume so the next start is not "cached"
    }
    expect(backend.extracted, hasLength(StreamPrefetcher.hintBudget));
    pf.hint(track(5));
    await pumpEventQueue();
    expect(backend.extracted, hasLength(StreamPrefetcher.hintBudget));
    now = now.add(StreamPrefetcher.hintWindow + const Duration(seconds: 1));
    pf.hint(track(5));
    await pumpEventQueue();
    expect(backend.extracted.last, 'v5');
  });

  test('the next queue item jumps ahead of queued hints', () async {
    final gate = Completer<void>();
    backend.extractGate = gate.future;
    for (var i = 0; i < 3; i++) {
      pf.hint(track(i));
    }
    await pumpEventQueue();
    pf.request('next');
    gate.complete();
    await pumpEventQueue();
    expect(backend.extracted, ['v0', 'v1', 'next', 'v2']);
    expect(backend.extractModes[2], ExtractMode.auto);
  });

  test('taking an id consumes it and cancels a queued start', () async {
    final gate = Completer<void>();
    backend.extractGate = gate.future;
    for (var i = 0; i < 3; i++) {
      pf.hint(track(i));
    }
    await pumpEventQueue();
    expect(pf.take('v2'), isNull);
    final joined = pf.take('v0');
    expect(joined, isNotNull);
    expect(pf.take('v0'), isNull);
    gate.complete();
    expect((await joined)!.url, contains('v0'));
    await pumpEventQueue();
    expect(backend.extracted, ['v0', 'v1']);
    pf.discard('v1');
    expect(pf.has('v1'), isFalse);
  });

  test('only the newest few extractions are kept', () async {
    for (var i = 0; i < StreamPrefetcher.capacity + 1; i++) {
      pf.request('r$i');
      await pumpEventQueue();
    }
    expect(pf.has('r0'), isFalse);
    expect(pf.has('r${StreamPrefetcher.capacity}'), isTrue);
  });

  test('old extractions expire', () async {
    pf.request('v0');
    await pumpEventQueue();
    expect(pf.has('v0'), isTrue);
    now = now.add(pf.ttl + const Duration(seconds: 1));
    expect(pf.has('v0'), isFalse);
    expect(pf.take('v0'), isNull);
  });
}

/// Answers any id (the fake catalogue only knows five), honouring the gates.
class _Backend extends ScriptedBackend {
  @override
  Future<StreamInfo> extractAudio(
    String videoId, {
    ExtractMode mode = ExtractMode.auto,
  }) async {
    extracted.add(videoId);
    extractModes.add(mode);
    if (extractGate case final gate?) await gate;
    if (extractFailures.isNotEmpty) throw extractFailures.removeAt(0);
    return StreamInfo(
      url: 'https://x/$videoId',
      title: videoId,
      source: 'innertube',
    );
  }
}
