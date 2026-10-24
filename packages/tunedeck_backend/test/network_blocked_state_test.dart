import 'package:test/test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

// What the core says first when Android blocks the UID: DNS fails, there is
// no Errno 13 anywhere (seen on the Pixel 6a).
const _dns = BackendException(
  ErrorCode.network,
  'ERROR: [youtube] abc: Unable to download API page: socket.gaierror: '
  '[Errno 7] No address associated with hostname',
);

const _eacces = BackendException(
  ErrorCode.network,
  'Failed to establish a new connection: [Errno 13] Permission denied',
);

Report _report(Object error) => composeReport(
  ReportInput(created: DateTime.utc(2026, 10, 24), error: error),
);

void main() {
  setUp(() => NetworkBlockedState.blocked = null);
  tearDown(() => NetworkBlockedState.blocked = null);

  test('unknown until the app sets it', () {
    expect(NetworkBlockedState.blocked, isNull);
  });

  group('errorText', () {
    test('blocked flag true: a DNS failure gets the Android text', () {
      NetworkBlockedState.blocked = true;
      expect(isNetworkBlocked(_dns), isTrue);
      expect(describeError(_dns), networkBlockedText);
    });

    for (final flag in [false, null]) {
      test('blocked flag $flag: a DNS failure stays "No connection"', () {
        NetworkBlockedState.blocked = flag;
        expect(isNetworkBlocked(_dns), isFalse);
        expect(describeError(_dns), _dns.message);
      });

      test('blocked flag $flag: Errno 13 still gets the Android text', () {
        NetworkBlockedState.blocked = flag;
        expect(describeError(_eacces), networkBlockedText);
      });
    }

    test('the flag never relabels a non-network error', () {
      NetworkBlockedState.blocked = true;
      const e = BackendException(ErrorCode.extractFailed, 'Video unavailable');
      expect(isNetworkBlocked(e), isFalse);
      expect(describeError(e), 'Video unavailable');
      expect(isNetworkBlocked(StateError('x')), isFalse);
    });
  });

  group('report classification', () {
    test('flag true: classified blocked, flag stated', () {
      NetworkBlockedState.blocked = true;
      final r = _report(_dns);
      expect(r.networkBlocked, isTrue);
      expect(
        r.text,
        contains(
          '**Classification:** $networkBlockedText '
          '(Android network blocked flag: true)',
        ),
      );
    });

    test('flag false: "No connection", flag stated', () {
      NetworkBlockedState.blocked = false;
      final r = _report(_dns);
      expect(r.networkBlocked, isFalse);
      expect(r.text, isNot(contains(networkBlockedText)));
      expect(
        r.text,
        contains(
          '**Classification:** No connection '
          '(Android network blocked flag: false)',
        ),
      );
    });

    test('flag unknown: Errno 13 is still classified blocked', () {
      final r = _report(_eacces);
      expect(r.networkBlocked, isTrue);
      expect(r.text, contains('(Android network blocked flag: unknown)'));
    });

    test('non-network errors get no classification line', () {
      NetworkBlockedState.blocked = true;
      final r = _report(StateError('x'));
      expect(r.networkBlocked, isFalse);
      expect(r.text, isNot(contains('**Classification:**')));
    });
  });
}
