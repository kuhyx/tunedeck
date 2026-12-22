import 'dart:math' as math;
import 'dart:typed_data';

/// An invented tune: notes are semitones above A3, `null` is a rest.
class Sample {
  /// Describes one tune.
  const new(this.title, this.notes, this.beat, {this.lyrics});

  /// Shown title; also the file name.
  final String title;

  /// Melody, one entry per beat.
  final List<int?> notes;

  /// Seconds per beat.
  final double beat;

  /// Timed lines in LRC form.
  final String? lyrics;

  /// Whole seconds, rounded up.
  int get seconds => (notes.length * beat).ceil();
}

/// The three tunes a new visitor starts with.
const samples = [
  Sample(
    'Paper Boats',
    [0, 4, 7, 12, 7, 4, 5, 9, 12, 9, 7, null, 4, 2, 0, null],
    0.5,
    lyrics:
        '[00:00.00]Fold a page into a boat\n'
        '[00:02.00]set it down and let it float\n'
        '[00:04.00]past the reeds and past the bend\n'
        '[00:06.00]where the little waters end\n',
  ),
  Sample('Night Tram', [
    7, 7, 10, 7, 5, null, 3, 5, 7, 7, 10, 12, 10, null, 7, 5, 3, null, //
  ], 0.4),
  Sample('Kettle Song', [12, 11, 7, 9, 12, 11, 7, 4, 5, 9, 7, null], 0.6),
];

const _rate = 22050;

/// Renders [sample] to a 16-bit mono WAV file.
Uint8List renderWav(Sample sample) {
  final perBeat = (sample.beat * _rate).round();
  final count = perBeat * sample.notes.length;
  final out = ByteData(44 + count * 2);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      out.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  out.setUint32(4, 36 + count * 2, Endian.little);
  text(8, 'WAVEfmt ');
  out
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, _rate, Endian.little)
    ..setUint32(28, _rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  out.setUint32(40, count * 2, Endian.little);
  for (var i = 0; i < count; i++) {
    final note = sample.notes[i ~/ perBeat];
    var value = 0.0;
    if (note != null) {
      final t = (i % perBeat) / _rate;
      final w = 2 * math.pi * 220 * math.pow(2, note / 12) * t;
      final envelope = math.min(1, t * 80) * math.exp(-3 * t / sample.beat);
      value = (math.sin(w) + 0.3 * math.sin(2 * w)) * envelope * 0.5;
    }
    out.setInt16(44 + i * 2, (value * 32767 / 1.3).round(), Endian.little);
  }
  return out.buffer.asUint8List();
}
