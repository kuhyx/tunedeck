import 'dart:async';

import 'package:test/test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

const _blocked = BackendException(
  ErrorCode.network,
  'Cannot reach music.youtube.com: <urlopen error [Errno 13] '
  'Permission denied>',
);

Future<Object> _caught(Future<Object?> f) async {
  try {
    await f;
  } on Object catch (e) {
    return e;
  }
  fail('expected a failure');
}

void main() {
  group('unwrapError', () {
    test('a failed record .wait yields its first underlying error', () async {
      final e = await _caught(
        (Future.value('v'), Future<int>.error(_blocked)).wait,
      );
      expect(e, isA<ParallelWaitError<Object?, Object?>>());
      expect(unwrapError(e), same(_blocked));
    });

    test('three- and four-field records unwrap too', () async {
      final three = await _caught(
        (Future.value(1), Future.value(2), Future<int>.error(_blocked)).wait,
      );
      expect(unwrapError(three), same(_blocked));
      final four = await _caught(
        (
          Future<int>.error(StateError('first')),
          Future.value(2),
          Future.value(3),
          Future<int>.error(_blocked),
        ).wait,
      );
      expect(unwrapError(four), isA<StateError>());
    });

    test('a failed list .wait yields its first underlying error', () async {
      final e = await _caught(
        [Future.value(1), Future<int>.error(_blocked)].wait,
      );
      expect(unwrapError(e), same(_blocked));
    });

    test('nested waits unwrap all the way down', () async {
      final inner = await _caught(
        (Future.value(1), Future<int>.error(_blocked)).wait,
      );
      final outer = await _caught(
        (Future.value(1), Future<int>.error(inner)).wait,
      );
      expect(unwrapError(outer), same(_blocked));
    });

    test('anything else is returned as is', () {
      expect(unwrapError(_blocked), same(_blocked));
      final s = StateError('x');
      expect(unwrapError(s), same(s));
    });
  });

  group('isNetworkBlocked', () {
    for (final marker in [
      '[Errno 13] Permission denied',
      'Permission denied',
      'connect: EACCES',
      'socket: EPERM',
      '[Errno 1] Operation not permitted',
    ]) {
      test('network error with "$marker"', () {
        expect(
          isNetworkBlocked(BackendException(ErrorCode.network, marker)),
          isTrue,
        );
      });
    }

    test('only network errors count', () {
      expect(
        isNetworkBlocked(
          const BackendException(ErrorCode.internal, 'Permission denied'),
        ),
        isFalse,
      );
      expect(
        isNetworkBlocked(
          const BackendException(ErrorCode.network, 'timed out'),
        ),
        isFalse,
      );
      expect(isNetworkBlocked(StateError('Permission denied')), isFalse);
    });
  });

  group('describeError / rawErrorText', () {
    test('blocked network gets the actionable text', () async {
      final e = await _caught(
        (Future.value(1), Future<int>.error(_blocked)).wait,
      );
      expect(describeError(e), networkBlockedText);
      expect(describeError(e), isNot(contains('ParallelWaitError')));
    });

    test('raw text keeps the core message and code', () async {
      final e = await _caught(
        (Future.value(1), Future<int>.error(_blocked)).wait,
      );
      expect(rawErrorText(e), contains('[Errno 13] Permission denied'));
      expect(rawErrorText(e), contains('network'));
      expect(rawErrorText(e), isNot(contains('ParallelWaitError')));
    });

    test('other errors keep their message', () {
      expect(
        describeError(const BackendException(ErrorCode.network, 'boom')),
        'boom',
      );
      expect(describeError(StateError('x')), 'Bad state: x');
    });
  });
}
