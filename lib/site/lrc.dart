/// One lyrics line; [at] is null in a file without time stamps.
typedef LyricLine = ({Duration? at, String text});

final _stamp = RegExp(r'^\[(\d+):(\d+(?:\.\d+)?)\]');
final _tag = RegExp(r'^\[[a-z]+:.*\]$');

/// Parses LRC or plain text.
List<LyricLine> parseLyrics(String source) {
  final lines = <LyricLine>[];
  var timed = false;
  for (var line in source.split('\n')) {
    line = line.trim();
    if (_tag.hasMatch(line)) continue;
    final stamps = <Duration>[];
    for (var m = _stamp.firstMatch(line); m != null;) {
      final ms = (double.parse(m[2]!) * 1000).round();
      stamps.add(Duration(minutes: int.parse(m[1]!), milliseconds: ms));
      line = line.substring(m.end);
      m = _stamp.firstMatch(line);
    }
    if (stamps.isEmpty) lines.add((at: null, text: line));
    for (final at in stamps) {
      timed = true;
      lines.add((at: at, text: line.trim()));
    }
  }
  if (timed) {
    lines
      ..removeWhere((l) => l.at == null)
      ..sort((a, b) => a.at!.compareTo(b.at!));
  }
  return lines;
}

/// Index of the line being sung at [position]; -1 before the first one.
int currentLine(List<LyricLine> lines, Duration position) =>
    lines.lastIndexWhere((l) => l.at != null && l.at! <= position);
