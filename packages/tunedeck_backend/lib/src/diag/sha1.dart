/// SHA-1, in pure Dart: the error signature needs a hash and the package
/// takes no dependencies (`package:crypto` would be a new pub dep).
library;

import 'dart:convert';
import 'dart:typed_data';

const int _mask = 0xffffffff;

int _rotl(int x, int n) => ((x << n) | (x >> (32 - n))) & _mask;

/// Lower-case hex SHA-1 of [text]'s UTF-8 bytes.
String sha1Hex(String text) {
  final bytes = utf8.encode(text);
  final bitLength = bytes.length * 8;
  // Message + 0x80 + zero pad to 56 mod 64 + 64-bit big-endian length.
  final padded = (bytes.length + 9 + 63) ~/ 64 * 64;
  final data = Uint8List(padded)
    ..setAll(0, bytes)
    ..[bytes.length] = 0x80;
  // Two 32-bit halves: dart2js has no setUint64.
  final view = ByteData.sublistView(data)
    ..setUint32(padded - 8, bitLength ~/ 0x100000000)
    ..setUint32(padded - 4, bitLength & _mask);
  final h = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0];
  final w = List<int>.filled(80, 0);
  for (var chunk = 0; chunk < padded; chunk += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = view.getUint32(chunk + i * 4);
    }
    for (var i = 16; i < 80; i++) {
      w[i] = _rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    }
    var [a, b, c, d, e] = h;
    for (var i = 0; i < 80; i++) {
      final (f, k) = switch (i) {
        < 20 => ((b & c) | (~b & d), 0x5a827999),
        < 40 => (b ^ c ^ d, 0x6ed9eba1),
        < 60 => ((b & c) | (b & d) | (c & d), 0x8f1bbcdc),
        _ => (b ^ c ^ d, 0xca62c1d6),
      };
      final t = (_rotl(a, 5) + (f & _mask) + e + k + w[i]) & _mask;
      e = d;
      d = c;
      c = _rotl(b, 30);
      b = a;
      a = t;
    }
    h[0] = (h[0] + a) & _mask;
    h[1] = (h[1] + b) & _mask;
    h[2] = (h[2] + c) & _mask;
    h[3] = (h[3] + d) & _mask;
    h[4] = (h[4] + e) & _mask;
  }
  return h.map((v) => v.toRadixString(16).padLeft(8, '0')).join();
}
