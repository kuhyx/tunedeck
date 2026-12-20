/// The "copy errors to prompt" report: one markdown document a user can
/// paste into Claude as-is, redacted, at most [reportCapBytes].
library;

import 'dart:convert';

import 'package:tunedeck_backend/src/diag/error_signature.dart';
import 'package:tunedeck_backend/src/diag/redact.dart';
import 'package:tunedeck_backend/src/error_text.dart';
import 'package:tunedeck_backend/src/network_blocked_state.dart';

/// First line of every report: tells Claude what it is looking at.
const String reportHeadline =
    'tunedeck error report — paste into Claude in ~/src/tunedeck to fix';

/// Hard size cap, in UTF-8 bytes: always under 15 kB, so the report pastes
/// into Claude whole (kuhy, 2026-12-20; was 50 KiB).
const int reportCapBytes = 14 * 1024;

/// Newest lines of each log that go in before the cap trims further.
const int reportLogLines = 500;

/// Everything a report is built from; collected by the Diagnostics host.
class ReportInput {
  /// Bundles the report's parts.
  const new({
    required this.created,
    this.error,
    this.stack,
    this.where = 'app',
    this.appVersion = 'unknown',
    this.gitSha = 'unknown',
    this.ytdlpVersion,
    this.device = 'unknown',
    this.snapshot = const {},
    this.dartLog = const [],
    this.logcat = const [],
    this.secrets = const [],
  });

  /// When the report was made.
  final DateTime created;

  /// The failure; null for a plain diagnostics snapshot.
  final Object? error;

  /// Its Dart stack, when known.
  final StackTrace? stack;

  /// Where it surfaced (`settings`, `flutter`, `platform`, ...).
  final String where;

  /// `versionName+versionCode`.
  final String appVersion;

  /// Short git sha the build was made from.
  final String gitSha;

  /// Installed yt-dlp, when the core answered.
  final String? ytdlpVersion;

  /// "Google Pixel 6a, Android 16 (SDK 36)".
  final String device;

  /// Network / power state (`tunedeck/diagnostics` `snapshot`).
  final Map<String, Object?> snapshot;

  /// Formatted Dart log lines, oldest first.
  final List<String> dartLog;

  /// Own-process logcat lines, oldest first.
  final List<String> logcat;

  /// Literal strings to redact as well (the upload password).
  final List<String> secrets;
}

/// A built report.
class Report {
  /// Creates a report.
  const new({
    required this.text,
    required this.signature,
    required this.networkBlocked,
    required this.created,
  });

  /// When it was made (the input's `created`).
  final DateTime created;

  /// The markdown, redacted and capped.
  final String text;

  /// 12-hex error signature; null for a diagnostics snapshot.
  final String? signature;

  /// Whether the error was classified as [networkBlockedText].
  final bool networkBlocked;
}

/// `2026-10-24T09:05:07Z`: UTC, whole seconds.
String isoSeconds(DateTime t) =>
    '${t.toUtc().toIso8601String().split('.').first.replaceAll('Z', '')}Z';

int _bytes(String s) => utf8.encode(s).length;

String _clip(String s, int chars) =>
    s.length <= chars ? s : '${s.substring(0, chars)}… (cut)';

Iterable<String> _flatten(Map<String, Object?> m, [String prefix = '']) sync* {
  for (final e in m.entries) {
    final key = '$prefix${e.key}';
    if (e.value case final Map<Object?, Object?> sub) {
      yield* _flatten(sub.cast<String, Object?>(), '$key.');
    } else {
      yield '$key: ${e.value}';
    }
  }
}

/// Builds the report for [input], trimming the oldest log lines (from
/// whichever log is bigger) until it fits [capBytes].
Report composeReport(ReportInput input, {int capBytes = reportCapBytes}) {
  String r(String s) => redact(s, secrets: input.secrets);
  final error = input.error;
  final raw = error == null ? '' : '$error';
  // The same rule as the UI text, plus the text-only match that also
  // catches Dart's own SocketExceptions.
  final blocked =
      error != null && (isNetworkBlocked(error) || classifyError(raw) != null);
  final head = StringBuffer('$reportHeadline\n\n');
  if (blocked || (error != null && isNetworkError(error))) {
    final flag = NetworkBlockedState.blocked ?? 'unknown';
    head.write(
      '**Classification:** ${blocked ? networkBlockedText : 'No connection'} '
      '(Android network blocked flag: $flag)\n\n',
    );
  }
  head
    ..write('## Error\n- where: ${input.where}\n')
    ..write(error == null ? '' : '- signature: ')
    ..write(error == null ? '' : '${errorSignature(error, input.stack)}\n')
    ..write('- created: ${isoSeconds(input.created)}\n\n');
  if (error == null) {
    head.write('No error: diagnostics snapshot.\n\n');
  } else {
    head
      ..write('~~~text\n${r(_clip(raw, 3000))}\n~~~\n\n### Dart stack\n')
      ..write('~~~text\n${r(_clip('${input.stack ?? 'none'}', 4000))}\n')
      ..write('~~~\n\n');
  }
  head
    ..write('## App\n- version: ${input.appVersion}\n')
    ..write('- git sha: ${input.gitSha}\n')
    ..write('- yt-dlp: ${input.ytdlpVersion ?? 'unknown'}\n')
    ..write('- device: ${input.device}\n\n## Network / power\n~~~text\n')
    ..write(r(_flatten(input.snapshot).join('\n')))
    ..write('\n~~~\n\n');
  final fixed = head.toString();
  final dart = _newest(input.dartLog, r);
  final cat = _newest(input.logcat, r);
  final text = _fit(fixed, dart, cat, capBytes);
  return Report(
    text: text,
    signature: error == null ? null : errorSignature(error, input.stack),
    networkBlocked: blocked,
    created: input.created,
  );
}

List<String> _newest(List<String> lines, String Function(String) r) => [
  for (final l
      in lines.length > reportLogLines
          ? lines.sublist(lines.length - reportLogLines)
          : lines)
    r(l),
];

String _section(String title, List<String> lines, int trimmed) {
  final note = trimmed == 0 ? '' : ', $trimmed older lines trimmed to fit';
  return '## $title (${lines.length} lines$note)\n~~~text\n'
      '${lines.join('\n')}\n~~~\n';
}

String _fit(String fixed, List<String> dart, List<String> cat, int cap) {
  // Slack covers the two section headers and their trimmed-count notes.
  final budget = cap - _bytes(fixed) - 200;
  final dartSizes = [for (final l in dart) _bytes(l) + 1];
  final catSizes = [for (final l in cat) _bytes(l) + 1];
  var dartTotal = dartSizes.fold(0, (a, b) => a + b);
  var catTotal = catSizes.fold(0, (a, b) => a + b);
  var dartFrom = 0;
  var catFrom = 0;
  while (dartTotal + catTotal > budget &&
      (dartFrom < dart.length || catFrom < cat.length)) {
    if (catFrom >= cat.length ||
        (dartFrom < dart.length && dartTotal >= catTotal)) {
      dartTotal -= dartSizes[dartFrom++];
    } else {
      catTotal -= catSizes[catFrom++];
    }
  }
  final text =
      '$fixed'
      '${_section('Dart log', dart.sublist(dartFrom), dartFrom)}\n'
      '${_section('logcat', cat.sublist(catFrom), catFrom)}';
  return _cutBytes(text, cap);
}

/// Last resort when the fixed part alone is too big: cut at [cap] bytes.
String _cutBytes(String text, int cap) {
  final bytes = utf8.encode(text);
  if (bytes.length <= cap) return text;
  final cut = utf8.decode(bytes.sublist(0, cap - 4), allowMalformed: true);
  return cut.replaceAll('�', '');
}
