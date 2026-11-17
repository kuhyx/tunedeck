/// Error signatures (one per root cause, so the PC can group reports) and
/// the "Android blocked the network" classification.
library;

import 'package:tunedeck_backend/src/backend_errors.dart';
import 'package:tunedeck_backend/src/diag/sha1.dart';
// One text for the UI and the report classification, so a file importing
// both libraries sees a single `networkBlockedText`.
import 'package:tunedeck_backend/src/error_text.dart'
    show isNetworkError, networkBlockedText, unwrapError;
import 'package:tunedeck_backend/src/network_blocked_state.dart';

final RegExp _token = RegExp('[A-Za-z0-9_-]+');
final RegExp _letter = RegExp('[A-Za-z]');
final RegExp _digit = RegExp('[0-9]');
final RegExp _idPunct = RegExp('[0-9_-]');
final RegExp _hex0x = RegExp('0x[0-9a-fA-F]+');
final RegExp _hexRun = RegExp(r'\b[0-9a-fA-F]{8,}\b');
final RegExp _digits = RegExp('[0-9]+');
final RegExp _spaces = RegExp(r'\s+');

/// [message] without the parts that differ between occurrences of the same
/// failure: video ids and long random tokens (`<id>`), hex ids (`<hex>`) and
/// every other digit run (`#`), whitespace collapsed.
String normalizeMessage(String message) {
  final ids = message.replaceAllMapped(_token, (m) {
    final t = m[0]!;
    final looksId =
        t.length == 11 && _letter.hasMatch(t) && _idPunct.hasMatch(t);
    final looksToken =
        t.length >= 16 && _letter.hasMatch(t) && _digit.hasMatch(t);
    return looksId || looksToken ? '<id>' : t;
  });
  return ids
      .replaceAll(_hex0x, '<hex>')
      .replaceAll(_hexRun, '<hex>')
      .replaceAll(_digits, '#')
      .replaceAll(_spaces, ' ')
      .trim();
}

final RegExp _frameNumber = RegExp(r'^#\d+\s+');
final RegExp _lineCol = RegExp(r'(\.dart)(?::\d+)+\)');

/// The first stack frame in tunedeck's own code (`package:tunedeck*`),
/// without its frame number and line/column, or '' when there is none.
String firstAppFrame(StackTrace? stack) {
  if (stack == null) return '';
  for (final line in stack.toString().split('\n')) {
    if (line.contains('package:tunedeck')) {
      return line
          .trim()
          .replaceFirst(_frameNumber, '')
          .replaceAllMapped(_lineCol, (m) => '${m[1]})');
    }
  }
  return '';
}

const String _parallelWait = 'ParallelWaitError';
final RegExp _parallelPrefix = RegExp(r'^ParallelWaitError(\([^)]*\))?: ');
final RegExp _leadingType = RegExp(r'^([A-Za-z_]\w*)');

/// What a [ParallelWaitError] wraps, as text (its toString minus the
/// prefix); other errors as themselves.
String errorMessage(Object error) {
  final text = '$error';
  if (_typeOf(error) != _parallelWait) return text;
  return text.replaceFirst(_parallelPrefix, '');
}

/// The error's type without type arguments; for a [ParallelWaitError] the
/// type of the (first) error it wraps, so both sign alike.
String errorTypeName(Object error) {
  final type = _typeOf(error);
  if (type != _parallelWait) return type;
  return _leadingType.firstMatch(errorMessage(error))?[1] ?? type;
}

String _typeOf(Object error) => '${error.runtimeType}'.split('<').first;

/// 12 hex of sha1(type + normalized message + first app frame); for a
/// network failure 12 hex of sha1([networkClass]) alone, so one outage
/// (any host, URL, DNS / timeout / EACCES form or wrapper) files one report.
String errorSignature(Object error, StackTrace? stack) {
  final network = networkClass(error);
  if (network != null) return sha1Hex(network).substring(0, 12);
  final key = [
    errorTypeName(error),
    normalizeMessage(errorMessage(error)),
    firstAppFrame(stack),
  ].join('\n');
  return sha1Hex(key).substring(0, 12);
}

final RegExp _denied = RegExp(
  r'Errno 13\]|errno = 13\b|EACCES|Errno 1\]|errno = 1\b|EPERM'
  '|Permission denied|Operation not permitted',
);
final RegExp _onConnection = RegExp(
  'ConnectionPool|NewConnectionError|establish a new connection|Socket'
  r'|socket|connect\(|Connection failed|BackendException\(network\)',
);

// What a network failure looks like as text, whatever code carries it
// (lower case; mirrors core/tunedeck_core/ytdlp_errors.py `_NETWORK_TEXT`).
// `Errno 13` alone is not here: a file that cannot be written says it too.
const List<String> _networkText = [
  '(caused by transporterror(',
  'nameresolutionerror',
  'failed to resolve',
  'no address associated with hostname',
  'name or service not known',
  'temporary failure in name resolution',
  'nodename nor servname',
  'getaddrinfo failed',
  'failed to establish a new connection',
  'connection refused',
  'connection reset',
  'network is unreachable',
  'timed out',
];

/// Whether [error] is a network-coded failure to reach the server at all
/// (offline, DNS, refused, timeout, or Android blocking the socket): the
/// phone's state, not a bug. An HTTP answer or a truncated read is not one.
bool isConnectionFailure(Object error) {
  final e = unwrapError(error);
  if (e is! BackendException || e.code != ErrorCode.network) return false;
  final lower = e.message.toLowerCase();
  return _networkText.any(lower.contains) ||
      (_denied.hasMatch(e.message) && _onConnection.hasMatch(e.message));
}

/// The coarse class a network failure signs as: `network:android-blocked`
/// when Android reports the app's network blocked or the socket was refused
/// (EACCES / EPERM), else `network:unreachable`; null for any other error.
/// [error] counts as network when, after unwrapping a [ParallelWaitError],
/// its code is network or its text matches a network marker.
String? networkClass(Object error) {
  final text = '${unwrapError(error)}';
  final lower = text.toLowerCase();
  final network =
      isNetworkError(error) ||
      classifyError(text) != null ||
      _networkText.any(lower.contains);
  if (!network) return null;
  final blocked =
      (NetworkBlockedState.blocked ?? false) || _denied.hasMatch(text);
  return blocked ? 'network:android-blocked' : 'network:unreachable';
}

/// [networkBlockedText] when [text] is a permission failure on a network
/// connection (what Android's per-UID network block looks like from inside
/// the app); null otherwise, so a file-permission error is not mislabelled.
String? classifyError(String text) =>
    _denied.hasMatch(text) && _onConnection.hasMatch(text)
    ? networkBlockedText
    : null;
