/// Error signatures (one per root cause, so the PC can group reports) and
/// the "Android blocked the network" classification.
library;

import 'package:tunedeck_backend/src/diag/sha1.dart';
// One text for the UI and the report classification, so a file importing
// both libraries sees a single `networkBlockedText`.
import 'package:tunedeck_backend/src/error_text.dart' show networkBlockedText;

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

/// 12 hex of sha1(type + normalized message + first app frame).
String errorSignature(Object error, StackTrace? stack) {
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

/// [networkBlockedText] when [text] is a permission failure on a network
/// connection (what Android's per-UID network block looks like from inside
/// the app); null otherwise, so a file-permission error is not mislabelled.
String? classifyError(String text) =>
    _denied.hasMatch(text) && _onConnection.hasMatch(text)
    ? networkBlockedText
    : null;
