/// The cover picture inside an MP4 audio file.
library;

import 'dart:io';
import 'dart:typed_data';

typedef _Range = ({int start, int end});

/// Where iTunes-style tags keep the cover.
const _boxes = ['moov', 'udta', 'meta', 'ilst', 'covr', 'data'];

/// `meta` starts with version + flags.
const _metaHeader = 4;

/// `data` starts with its type and locale.
const _dataHeader = 8;

/// The JPEG / PNG bytes of the cover in the .m4a at [path]; null when it has
/// none or is another kind of file. Reads box headers and the cover only,
/// never the audio.
Future<Uint8List?> embeddedCover(String path) async {
  final file = await File(path).open();
  try {
    var range = (start: 0, end: await file.length());
    for (final name in _boxes) {
      final box = await _find(file, name, range);
      if (box == null) return null;
      range = (
        start: box.start + (name == 'meta' ? _metaHeader : 0),
        end: box.end,
      );
    }
    final start = range.start + _dataHeader;
    if (start >= range.end) return null;
    await file.setPosition(start);
    return await file.read(range.end - start);
  } finally {
    await file.close();
  }
}

/// The content of the first box called [name] in [within].
Future<_Range?> _find(RandomAccessFile file, String name, _Range within) async {
  var at = within.start;
  while (at + 8 <= within.end) {
    await file.setPosition(at);
    final head = ByteData.sublistView(await file.read(16));
    if (head.lengthInBytes < 8) return null;
    final size32 = head.getUint32(0);
    final wide = size32 == 1 && head.lengthInBytes == 16; // 64-bit size
    final size = switch (size32) {
      0 => within.end - at, // up to the end
      1 when wide => head.getUint64(8),
      _ => size32,
    };
    final header = wide ? 16 : 8;
    final end = at + size;
    if (size < header || end > within.end) return null; // not an MP4
    final type = String.fromCharCodes(Uint8List.sublistView(head, 4, 8));
    if (type == name) return (start: at + header, end: end);
    at = end;
  }
  return null;
}
