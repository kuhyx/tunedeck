import 'package:test/test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

// The five messages one outage produced on the Pixel 6a (2026-10-24): four
// signatures before this, one or two (blocked vs unreachable) after.
const _maxRetries = BackendException(
  ErrorCode.network,
  "HTTPSConnectionPool(host='music.youtube.com', port=443): Max retries "
  'exceeded with url: /youtubei/v1/search?alt=json&key=AIzaSyC9XL3Z... '
  '(Caused by NewConnectionError(... [Errno 7] No address associated '
  'with hostname))',
);
const _extractDns = BackendException(
  ErrorCode.extractFailed,
  'ERROR: query "lofi8264" page 1: Unable to download API page: '
  "HTTPSConnection(host='www.youtube.com', port=443): Failed to resolve "
  "'www.youtube.com' ([Errno 7] No address associated with hostname)",
);
const _readTimeout = BackendException(
  ErrorCode.network,
  "HTTPSConnectionPool(host='music.youtube.com', port=443): Read timed out. "
  '(read timeout=30)',
);
const _queryDns = BackendException(
  ErrorCode.network,
  'ERROR: query "lo-fi" page 1: Unable to download API page: '
  "HTTPSConnection(host='www.youtube.com', port=443): Failed to resolve "
  "'www.youtube.com' ([Errno 7] ...)",
);
const _eacces = BackendException(
  ErrorCode.network,
  "HTTPSConnectionPool(host='music.youtube.com', port=443): Max retries "
  'exceeded with url: / (Caused by NewConnectionError("HTTPSConnection('
  "host='music.youtube.com', port=443): Failed to establish a new "
  'connection: [Errno 13] Permission denied"))',
);

Future<Object> _parallel(Object inner) async {
  try {
    await (Future<int>.error(inner), Future.value(1)).wait;
  } on Object catch (e) {
    return e;
  }
  throw StateError('wait did not fail');
}

StackTrace _stack(String file) =>
    StackTrace.fromString('#0      f (package:tunedeck/$file.dart:3:1)\n');

const _blockedSig = 'f78b2ee5848b'; // sha1('network:android-blocked')
const _unreachableSig = '433d837ad6a5'; // sha1('network:unreachable')

void main() {
  setUp(() => NetworkBlockedState.blocked = null);
  tearDown(() => NetworkBlockedState.blocked = null);

  Future<List<Object>> outage() async => [
    _maxRetries,
    _extractDns,
    _readTimeout,
    _queryDns,
    await _parallel(_eacces),
  ];

  test('flag unknown: the outage is unreachable, EACCES is blocked', () async {
    var i = 0;
    final sigs = [
      for (final e in await outage()) errorSignature(e, _stack('f${i++}')),
    ];
    expect(sigs, [
      _unreachableSig,
      _unreachableSig,
      _unreachableSig,
      _unreachableSig,
      _blockedSig,
    ]);
  });

  test('flag blocked: the whole outage is one signature', () async {
    NetworkBlockedState.blocked = true;
    final sigs = {for (final e in await outage()) errorSignature(e, null)};
    expect(sigs, {_blockedSig});
  });

  test('flag false: EACCES on the socket still counts as blocked', () {
    NetworkBlockedState.blocked = false;
    expect(errorSignature(_eacces, null), _blockedSig);
    expect(errorSignature(_readTimeout, null), _unreachableSig);
  });

  test('a network marker in a non-network code signs as network', () {
    const e = BackendException(ErrorCode.internal, 'urlopen: timed out');
    expect(errorSignature(e, null), _unreachableSig);
  });

  test('a non-network error keeps its distinct, stable signature', () {
    const e = BackendException(
      ErrorCode.internal,
      "KeyError: 'playbackTracking'",
    );
    NetworkBlockedState.blocked = true;
    // Today's algorithm: sha1(type + normalized message + app frame).
    expect(errorSignature(e, null), '3603b01680cb');
    expect(errorSignature(e, _stack('a')), isNot(errorSignature(e, null)));
  });

  test('a file-permission Errno 13 is not a network failure', () {
    const e = BackendException(
      ErrorCode.internal,
      "PermissionError: [Errno 13] Permission denied: '/storage/x.m4a'",
    );
    expect(errorSignature(e, null), isNot(anyOf(_blockedSig, _unreachableSig)));
  });
}
