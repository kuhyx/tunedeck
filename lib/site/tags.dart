import 'dart:convert';
import 'dart:typed_data';

/// What a file says about itself.
typedef Tags = ({String title, String? artist, String? album});

/// Reads the ID3v2 text frames of [bytes]; anything missing comes from the
/// file [name] (`Artist - Title.ext`).
Tags readTags(String name, Uint8List bytes) {
  final frames = _id3(bytes);
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final dash = stem.indexOf(' - ');
  return (
    title: frames['TIT2'] ?? (dash < 0 ? stem : stem.substring(dash + 3)),
    artist: frames['TPE1'] ?? (dash < 0 ? null : stem.substring(0, dash)),
    album: frames['TALB'],
  );
}

Map<String, String> _id3(Uint8List b) {
  final out = <String, String>{};
  // Versions 2.3 and 2.4 share the frame layout this reads.
  if (b.length < 10 || String.fromCharCodes(b, 0, 3) != 'ID3' || b[3] < 3) {
    return out;
  }
  int syncsafe(int at) =>
      (b[at] << 21) | (b[at + 1] << 14) | (b[at + 2] << 7) | b[at + 3];
  final end = (10 + syncsafe(6)).clamp(0, b.length);
  var at = 10;
  while (at + 10 <= end && b[at] != 0) {
    final id = String.fromCharCodes(b, at, at + 4);
    final size = b[3] == 4
        ? syncsafe(at + 4)
        : ByteData.sublistView(b, at + 4, at + 8).getUint32(0);
    final next = at + 10 + size;
    if (size < 1 || next > end) break;
    if (id.startsWith('T')) {
      final text = _decode(b[at + 10], b.sublist(at + 11, next));
      if (text.isNotEmpty) out[id] = text;
    }
    at = next;
  }
  return out;
}

String _decode(int encoding, Uint8List data) {
  String text;
  if (encoding == 1 || encoding == 2) {
    var little = false;
    var start = 0;
    if (encoding == 1 && data.length >= 2) {
      little = data[0] == 0xFF;
      start = 2;
    }
    text = String.fromCharCodes([
      for (var i = start; i + 1 < data.length; i += 2)
        if (little)
          data[i] | data[i + 1] << 8
        else
          data[i] << 8 | data[i + 1],
    ]);
  } else if (encoding == 3) {
    text = utf8.decode(data, allowMalformed: true);
  } else {
    text = latin1.decode(data);
  }
  return text.split('\u0000').first.trim();
}
