import 'dart:io';
import 'dart:typed_data';

/// Writes an .m4a that holds nothing but [cover]; returns its path.
String coveredSong(Directory dir, List<int> cover) {
  var bytes = [0, 0, 0, 13, 0, 0, 0, 0, ...cover];
  for (final box in ['data', 'covr', 'ilst', 'meta', 'udta', 'moov']) {
    if (box == 'meta') bytes = [0, 0, 0, 0, ...bytes];
    final size = ByteData(4)..setUint32(0, 8 + bytes.length);
    bytes = [...size.buffer.asUint8List(), ...box.codeUnits, ...bytes];
  }
  return (File('${dir.path}/song.m4a')..writeAsBytesSync(bytes)).path;
}
