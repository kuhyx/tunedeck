/// The fixed upload layout on the dufs server. The PC side (part C) reads
/// exactly these paths, so they change only together with it:
///
/// - error reports: `/tunedeck-logs/errors/<device>_<yyyymmddTHHMMSSZ>_<sig>.md`
/// - normal logs:   `/tunedeck-logs/logs/<device>/<yyyy-mm-dd>/<HHMMSSZ>.log`
library;

import 'package:tunedeck_backend/diagnostics.dart';

/// Root collection the upload login is scoped to.
const String uploadRoot = '/tunedeck-logs';

String _two(int n) => n.toString().padLeft(2, '0');

String _date(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

String _time(DateTime t) =>
    '${_two(t.hour)}${_two(t.minute)}${_two(t.second)}Z';

/// `20261024T090507Z` (UTC).
String compactStamp(DateTime time) {
  final t = time.toUtc();
  return '${_date(t).replaceAll('-', '')}T${_time(t)}';
}

/// File name of one error report (also its name in the outbox).
String errorReportName(String deviceId, DateTime created, String signature) =>
    '${deviceId}_${compactStamp(created)}_$signature.md';

/// Server path of the error report called [name].
String errorReportPath(String name) => '$uploadRoot/errors/$name';

/// Server path of a normal log upload made at [time].
String logPath(String deviceId, DateTime time) {
  final t = time.toUtc();
  return '$uploadRoot/logs/$deviceId/${_date(t)}/${_time(t)}.log';
}

/// The uploaded error report: YAML front matter, then the exact
/// copy-to-prompt [report] text.
String errorReportFile({
  required String signature,
  required DateTime created,
  required String appVersion,
  required String gitSha,
  required String deviceId,
  required String report,
}) =>
    '---\n'
    'kind: tunedeck-error-report\n'
    'signature: $signature\n'
    'created: ${isoSeconds(created)}\n'
    'app_version: $appVersion\n'
    'git_sha: $gitSha\n'
    'device: $deviceId\n'
    '---\n'
    '$report';

/// [base] (any trailing slash dropped) + [path].
Uri uploadUri(String base, String path) {
  final trimmed = base.endsWith('/')
      ? base.substring(0, base.length - 1)
      : base;
  return Uri.parse('$trimmed$path');
}

/// Every collection above the file at [path], outermost first, each with a
/// trailing slash (what MKCOL wants).
List<String> parentDirs(String path) {
  final parts = path.split('/').where((p) => p.isNotEmpty).toList()
    ..removeLast();
  return [
    for (var i = 1; i <= parts.length; i++) '/${parts.take(i).join('/')}/',
  ];
}
