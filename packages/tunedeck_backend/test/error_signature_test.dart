import 'package:test/test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

const _eacces =
    "HTTPSConnectionPool(host='music.youtube.com', port=443): Max retries "
    'exceeded with url: /youtubei/v1/browse?alt=json (Caused by '
    "NewConnectionError('<urllib3.connection.HTTPSConnection object at "
    "0x7a3f21c0d0>: Failed to establish a new connection: [Errno 13] "
    "Permission denied'))";

StackTrace _stack(String appFrameLine) => StackTrace.fromString(
  '#0      Future.wait (dart:async/future.dart:520:7)\n'
  '#1      $appFrameLine\n'
  '#2      main (package:tunedeck/main.dart:9:3)\n',
);

void main() {
  test('sha1 matches the known vectors', () {
    expect(sha1Hex(''), 'da39a3ee5e6b4b0d3255bfef95601890afd80709');
    expect(sha1Hex('abc'), 'a9993e364706816aba3e25717850c26c9cd0d89d');
    expect(sha1Hex('a' * 1000), '291e9a6c66994949b57ba5e650361e98fc36b1ba');
  });

  test('normalizeMessage strips digits, hex ids and video ids', () {
    expect(
      normalizeMessage(
        'extract dQw4w9WgXcQ failed at 0x7f00ab12 job 3fa2c9e1d0 try 12',
      ),
      'extract <id> failed at <hex> job <hex> try #',
    );
  });

  test('normalizeMessage keeps plain 11-letter words', () {
    expect(
      normalizeMessage('connections permissions'),
      'connections permissions',
    );
  });

  test('firstAppFrame: first package:tunedeck frame, no line numbers', () {
    final s = _stack(
      '_SettingsState._load '
      '(package:tunedeck_local/src/settings_screen.dart:77:5)',
    );
    expect(
      firstAppFrame(s),
      '_SettingsState._load (package:tunedeck_local/src/settings_screen.dart)',
    );
    expect(firstAppFrame(null), '');
  });

  test('signature: 12 hex, stable across ids and line numbers', () {
    // Not network-coded: network failures sign by class (see
    // network_signature_test.dart), without message or frame.
    const a = BackendException(ErrorCode.notFound, 'video abcdEFGH_12 x 13');
    const b = BackendException(ErrorCode.notFound, 'video zyxwVUTS-98 x 99');
    final sa = errorSignature(a, _stack('f (package:tunedeck/a.dart:1:1)'));
    final sb = errorSignature(b, _stack('f (package:tunedeck/a.dart:40:2)'));
    expect(sa, matches(RegExp(r'^[0-9a-f]{12}$')));
    expect(sa, sb);
    const c = BackendException(ErrorCode.internal, 'video abcdEFGH_12 x 13');
    expect(errorSignature(c, null), isNot(sa));
    final other = _stack('g (package:tunedeck/b.dart:1:1)');
    expect(errorSignature(a, other), isNot(sa));
  });

  test('a ParallelWaitError signs like the error it wraps', () async {
    const inner = BackendException(ErrorCode.network, _eacces);
    Object? caught;
    try {
      await (Future<int>.error(inner), Future.value(1)).wait;
    } on Object catch (e) {
      caught = e;
    }
    expect(caught, isA<ParallelWaitError<Object?, Object?>>());
    expect(errorTypeName(caught!), 'BackendException');
    expect(errorSignature(caught, null), errorSignature(inner, null));
  });

  test('EACCES / EPERM on a connection is classified as blocked network', () {
    expect(classifyError(_eacces), networkBlockedText);
    expect(
      classifyError(
        'SocketException: Connection failed (OS Error: Operation not '
        'permitted, errno = 1), address = music.youtube.com',
      ),
      networkBlockedText,
    );
    expect(
      classifyError('BackendException(network): [Errno 13] Permission denied'),
      networkBlockedText,
    );
  });

  test('a file-permission Errno 13 is not a network block', () {
    expect(
      classifyError(
        "PermissionError: [Errno 13] Permission denied: '/storage/x.m4a'",
      ),
      isNull,
    );
    expect(classifyError('Connection reset by peer'), isNull);
  });
}
