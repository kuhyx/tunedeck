/// The Downloads search box: a small query language over LocalTracks.
///
/// Whitespace-separated terms, all of which must match (AND):
/// - bare words / `"a phrase"`: title, artist or album contains it;
/// - `title:` `artist:` `album:` `path:` (aliases `name:` `by:` `file:`):
///   contains (`:`) or equals (`=`), case-insensitive;
/// - `size` `dur` `added` with `<` `<=` `>` `>=` `=` (`:` = `=`):
///   `size>100M` (K/M/G/T SI, KiB/MiB/GiB binary), `dur<10m` (s/m/h,
///   `1h30m`, `3:20`), `added<7d` (age: h/d/w/mo/y; `<` = newer) or
///   `added>2026-10-01` (a day or `2026-10` month);
/// - `src:` (aliases `source:` `kind:` `type:`) rss/ytm/yt/local, `is:dub`;
/// - a leading `-` negates any term.
/// A term that does not parse is reported in [DownloadQuery.errors] and
/// skipped; the rest still filters. Parsing never throws.
/// When no file holds the typed text, [DownloadQuery.pick] gives the closest
/// ones that pass every other term: a search for a name is never empty.
library;

import 'package:fuzzy_search/fuzzy_search.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/query_values.dart';

typedef _Test = bool Function(LocalTrack t);

_Test _not(_Test test) =>
    (t) => !test(t);

final _keyed = RegExp(r'^([a-zA-Z]+)(<=|>=|:|=|<|>)(.*)$', dotAll: true);

const _keys = {
  'title': 'title',
  'name': 'title',
  'artist': 'artist',
  'by': 'artist',
  'album': 'album',
  'path': 'path',
  'file': 'path',
  'size': 'size',
  'sz': 'size',
  'dur': 'dur',
  'duration': 'dur',
  'len': 'dur',
  'length': 'dur',
  'added': 'added',
  'age': 'added',
  'date': 'added',
  'src': 'src',
  'source': 'src',
  'kind': 'src',
  'type': 'src',
  'is': 'is',
};

/// A parsed query: [matches] applies every valid term, [pick] searches a list.
class DownloadQuery {
  const new _(this._tests, this._strict, this._typed, this.errors);

  /// Parses [text]; ages and dates are relative to [now].
  factory parse(String text, {required DateTime now}) {
    final tests = <_Test>[];
    final strict = <_Test>[];
    final typed = <_Typed>[];
    final errors = <String>[];
    for (final raw in _split(text, errors)) {
      final negate = raw.length > 1 && raw.startsWith('-');
      final body = negate ? raw.substring(1) : raw;
      final test = _term(body, now, errors);
      if (test == null) continue;
      final signed = negate ? _not(test) : test;
      tests.add(signed);
      if (_typedIn(body) case final words? when !negate) {
        typed.add(words);
      } else {
        strict.add(signed);
      }
    }
    return DownloadQuery._(tests, strict, typed, errors);
  }

  final List<_Test> _tests;

  /// The terms a slip of the finger does not explain: numbers, kinds, `=`, `-`.
  final List<_Test> _strict;

  /// The text to look for, which may hold a slip.
  final List<_Typed> _typed;

  /// One message per term that did not parse.
  final List<String> errors;

  /// Whether no term filters anything.
  bool get isEmpty => _tests.isEmpty;

  /// Whether [t] passes every valid term.
  bool matches(LocalTrack t) => _tests.every((test) => test(t));

  /// The [files] that pass every valid term, in their order. When the text
  /// fits none, the closest of those that pass the other terms.
  List<LocalTrack> pick(Iterable<LocalTrack> files) {
    final found = files.where(matches).toList();
    if (found.isNotEmpty || _typed.isEmpty) return found;
    final byPath = _typed.any((term) => term.key == 'path');
    return fuzzyFilter(
      _typed.map((term) => term.text).join(' '),
      files.where((t) => _strict.every((test) => test(t))),
      (t) => [t.title, t.artist, t.album, if (byPath) t.path],
    );
  }
}

/// Text to look for, and the field it was typed for, if any.
typedef _Typed = ({String? key, String text});

/// The text of a term that looks for text, or null for any other term.
_Typed? _typedIn(String body) {
  final m = _keyed.firstMatch(body);
  if (m == null || body.startsWith('"')) {
    return (key: null, text: _unquote(body));
  }
  final key = _keys[m[1]!.toLowerCase()];
  final isText = const {'title', 'artist', 'album', 'path'}.contains(key);
  return isText && m[2] == ':' ? (key: key, text: _unquote(m[3]!)) : null;
}

/// Splits on whitespace outside double quotes; quotes stay in the token.
List<String> _split(String text, List<String> errors) {
  final out = <String>[];
  final buf = StringBuffer();
  var quoted = false;
  for (final c in text.split('')) {
    if (c == '"') quoted = !quoted;
    if (!quoted && c.trim().isEmpty) {
      if (buf.isNotEmpty) out.add(buf.toString());
      buf.clear();
    } else {
      buf.write(c);
    }
  }
  if (buf.isNotEmpty) out.add(buf.toString());
  if (quoted) errors.add('Unclosed quote in "${out.last}"');
  return out;
}

String _unquote(String v) => v.replaceAll('"', '');

bool _has(String? field, String needle) =>
    field != null && field.toLowerCase().contains(needle);

_Test? _term(String body, DateTime now, List<String> errors) {
  final m = _keyed.firstMatch(body);
  if (m == null || body.startsWith('"')) {
    final word = _unquote(body).toLowerCase();
    if (word.isEmpty) return null;
    return (t) =>
        _has(t.title, word) || _has(t.artist, word) || _has(t.album, word);
  }
  final (name, op, value) = (m[1]!.toLowerCase(), m[2]!, _unquote(m[3]!));
  final key = _keys[name];
  _Test? fail(String why) {
    errors.add('$body: $why');
    return null;
  }

  if (key == null) {
    return fail('unknown filter "$name" (quote it to search the text)');
  }
  return switch (key) {
    'title' || 'artist' || 'album' || 'path' => _text(key, op, value, fail),
    'size' => _number(
      op,
      parseSize(value),
      (t) => t.sizeBytes,
      fail,
      'size: expected a size like 100M, 1.5G or 500KB',
    ),
    'dur' => _number(
      op,
      parseDuration(value),
      (t) => t.durationS,
      fail,
      'dur: expected a length with a unit, like 90s, 10m, 1h30m or 3:20',
    ),
    'added' => _added(op, value, now, fail),
    _ => _kind(key, op, value.toLowerCase(), fail),
  };
}

typedef _Fail = _Test? Function(String why);

_Test? _text(String key, String op, String value, _Fail fail) {
  if (op != ':' && op != '=') {
    return fail('$key takes : (contains) or = (equals)');
  }
  final v = value.toLowerCase();
  String? field(LocalTrack t) => switch (key) {
    'title' => t.title,
    'artist' => t.artist,
    'album' => t.album,
    _ => t.path,
  };
  return op == '='
      ? (t) => field(t)?.toLowerCase() == v
      : (t) => _has(field(t), v);
}

bool _compare(num a, String op, num b) => switch (op) {
  '<' => a < b,
  '<=' => a <= b,
  '>' => a > b,
  '>=' => a >= b,
  _ => a == b,
};

_Test? _number(
  String op,
  int? limit,
  int? Function(LocalTrack t) field,
  _Fail fail,
  String why,
) {
  if (limit == null) return fail(why);
  return (t) => switch (field(t)) {
    final int v => _compare(v, op, limit),
    null => false,
  };
}

_Test? _added(String op, String value, DateTime now, _Fail fail) {
  if (parseDateSpan(value, now) case (final start, final end)) {
    return (t) => switch (t.addedAt) {
      null => false,
      final at => switch (op) {
        '<' => at.isBefore(start),
        '<=' => at.isBefore(end),
        '>' => !at.isBefore(end),
        '>=' => !at.isBefore(start),
        _ => !at.isBefore(start) && at.isBefore(end),
      },
    };
  }
  final age = parseAge(value);
  if (age == null || op == ':' || op == '=') {
    return fail(
      'added: expected an age like 3h, 7d, 2w, 1mo (mo = months) or 1y '
      'with < or >, or a date like 2026-10-01',
    );
  }
  return (t) => switch (t.addedAt) {
    null => false,
    final at => _compare(now.difference(at).inSeconds, op, age.inSeconds),
  };
}

_Test? _kind(String key, String op, String value, _Fail fail) {
  if (op != ':' && op != '=') return fail('$key takes :');
  if (key == 'is' && (value == 'dub' || value == 'aidub')) {
    return (t) => t.aiDub;
  }
  final kind = kindWords[value];
  if (kind == null) {
    final extra = key == 'is' ? ', dub' : '';
    return fail('unknown kind "$value" (rss, ytm, yt, local$extra)');
  }
  return (t) => kindOf(t) == kind;
}
