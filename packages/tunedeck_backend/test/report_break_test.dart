import 'package:test/test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

class _Recorder extends NoopDiagnostics {
  final List<(Object, StackTrace?, String)> reports = [];

  @override
  void reportError(Object error, StackTrace? stack, {String where = 'app'}) =>
      reports.add((error, stack, where));
}

void main() {
  late _Recorder d;

  setUp(() {
    d = _Recorder();
    Diagnostics.instance = d;
    addTearDown(() => Diagnostics.instance = const NoopDiagnostics());
  });

  test('a break is reported with its stack and where', () {
    final error = StateError('boom');
    final stack = StackTrace.current;
    reportBreak(error, stack, where: 'home');
    expect(d.reports.single, (error, stack, 'home'));
  });

  test('a missing stack becomes the current one', () {
    reportBreak(StateError('boom'), null, where: 'home');
    expect(d.reports.single.$2, isNotNull);
  });

  test('logged out and no-YouTube are expected states', () {
    for (final code in [ErrorCode.notLoggedIn, ErrorCode.youtubeUnavailable]) {
      final e = BackendException(code, 'x');
      expect(isExpectedState(e), isTrue);
      reportBreak(e, null, where: 'home');
    }
    expect(isExpectedState(StateError('x')), isFalse);
    expect(d.reports, isEmpty);
  });

  // The messages the Pixel filed (2026-11-08 .. 11-12), verbatim up to the
  // report's cut: content YouTube does not serve, an artist id with no page,
  // a phone with no connection. Each is shown, none is a break.
  const expected = <String, BackendException>{
    'upcoming live event': BackendException(
      ErrorCode.extractFailed,
      'ERROR: [youtube] QAvIv5UujBU: This live event will begin in 9 hours.',
    ),
    'premiere': BackendException(
      ErrorCode.extractFailed,
      'ERROR: [youtube] QAvIv5UujBU: Premieres in 3 hours',
    ),
    'unavailable video': BackendException(
      ErrorCode.extractFailed,
      'ERROR: [youtube] WhVcXxPqMvQ: Video unavailable. This video is not '
      'available',
    ),
    'private video': BackendException(
      ErrorCode.extractFailed,
      'ERROR: [youtube] WhVcXxPqMvQ: Private video. Sign in if you have '
      'been granted access to this video',
    ),
    'login-only tab': BackendException(
      ErrorCode.extractFailed,
      'ERROR: [youtube:tab] UChl-XKVVBAzoEVsnbOfpcqw: Playlists that require '
      'authentication may not extract correctly without a successful webpage '
      'download. If you are not downloading private content, or your cookies '
      'are only for the first account and channel, pass "--extractor-args '
      'youtubetab:skip=authcheck" to skip this check',
    ),
    'unknown artist': BackendException(
      ErrorCode.notFound,
      'no artist UCjdOnSjVvi7OA-rrMWOXRFA',
    ),
    'unknown channel': BackendException(
      ErrorCode.notFound,
      'no channel UCjdOnSjVvi7OA-rrMWOXRFA: ERROR: This channel does not '
      'exist.',
    ),
    'no connection': BackendException(
      ErrorCode.network,
      'ERROR: [youtube] bSNNNMYmTKQ: Unable to download API page: '
      "HTTPSConnection(host='www.youtube.com', port=443): Failed to "
      'establish a new connection: [Errno 101] Network is unreachable',
    ),
    'DNS down': BackendException(
      ErrorCode.network,
      "HTTPSConnectionPool(host='music.youtube.com', port=443): Max retries "
      'exceeded (Caused by NameResolutionError(... Failed to resolve))',
    ),
  };
  for (final MapEntry(key: name, value: e) in expected.entries) {
    test('$name is an expected state, not reported', () {
      expect(isExpectedState(e), isTrue);
      reportBreak(e, null, where: 'player');
      expect(d.reports, isEmpty);
    });
  }

  // Failures the app can do something about stay breaks (C9).
  const breaks = <String, BackendException>{
    'bot check': BackendException(
      ErrorCode.extractFailed,
      "ERROR: [youtube] abcdefghijk: Sign in to confirm you're not a bot.",
    ),
    'format gone': BackendException(
      ErrorCode.extractFailed,
      'ERROR: [youtube] abcdefghijk: Requested format is not available',
    ),
    'lost download job': BackendException(
      ErrorCode.notFound,
      'no download job j-1',
    ),
    'history ping HTTP 500': BackendException(
      ErrorCode.network,
      'history ping returned HTTP 500',
    ),
    'truncated read': BackendException(
      ErrorCode.network,
      "('Connection aborted.', RemoteDisconnected('Remote end closed "
      "connection without response'))",
    ),
    'internal': BackendException(ErrorCode.internal, "KeyError: 'x'"),
  };
  for (final MapEntry(key: name, value: e) in breaks.entries) {
    test('$name is still a break', () {
      expect(isExpectedState(e), isFalse);
      reportBreak(e, null, where: 'player');
      expect(d.reports, hasLength(1));
    });
  }
}
