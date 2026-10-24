/// Strips credentials from text before it leaves the device (logs, reports,
/// uploads). Search queries and titles are kept: they are what a bug report
/// needs and they are not secrets.
library;

/// What every redacted value is replaced with.
const String redacted = '[REDACTED]';

// Header lines: `Cookie: ...` / `Set-Cookie: ...` / `Authorization: ...`.
final RegExp _headerLine = RegExp(
  r'^(\s*(?:set-)?cookie|\s*authorization)(\s*:\s*)(.*)$',
  caseSensitive: false,
  multiLine: true,
);

// The same headers inside a dict / JSON repr: 'Cookie': '...'.
final RegExp _headerQuoted = RegExp(
  r'''(["']((?:set-)?cookie|authorization)["']\s*:\s*)(["'])(.*?)\3''',
  caseSensitive: false,
);

// Google auth cookie values wherever they appear (jar dumps, URLs, reprs).
final RegExp _authCookie = RegExp(
  r'\b((?:__Secure-[\w-]+)|(?:__Host-[\w-]+)|SAPISID|APISID|LOGIN_INFO'
  r'|SIDCC|HSID|SSID|SID)=([^;\s"&]+)',
);

// Bot-check tokens: po_token / poToken / visitor_data / visitorData, and the
// `pot=` query parameter of a stream URL.
final RegExp _tokenValue = RegExp(
  r'''(\b(?:po_?token|visitor_?data)["']?\s*[:=]\s*)(["']?)([^"'\s,&}]+)\2''',
  caseSensitive: false,
);
final RegExp _potParam = RegExp('([?&]pot=)([^&\\s"\']+)');

/// Keys whose values [redactParams] masks wholesale.
final RegExp _secretKey = RegExp(
  'cookie|password|passwd|token|authorization|visitor|sapisid',
  caseSensitive: false,
);

/// [text] with headers, auth cookies, bot-check tokens and every literal in
/// [secrets] (e.g. the upload password) replaced by [redacted].
String redact(String text, {Iterable<String> secrets = const []}) {
  var out = text
      .replaceAllMapped(_headerLine, (m) => '${m[1]}${m[2]}$redacted')
      .replaceAllMapped(_headerQuoted, (m) => '${m[1]}${m[3]}$redacted${m[3]}')
      .replaceAllMapped(_authCookie, (m) => '${m[1]}=$redacted')
      .replaceAllMapped(_tokenValue, (m) => '${m[1]}${m[2]}$redacted${m[2]}')
      .replaceAllMapped(_potParam, (m) => '${m[1]}$redacted');
  for (final s in secrets) {
    if (s.isNotEmpty) out = out.replaceAll(s, redacted);
  }
  return out;
}

/// A copy of [params] with every secret-looking key's value masked
/// (recursively through maps and lists).
Map<String, Object?> redactParams(Map<String, Object?> params) => {
  for (final e in params.entries)
    e.key: _secretKey.hasMatch(e.key) ? redacted : _redactValue(e.value),
};

Object? _redactValue(Object? v) => switch (v) {
  final Map<String, Object?> m => redactParams(m),
  final List<Object?> l => [for (final x in l) _redactValue(x)],
  _ => v,
};
