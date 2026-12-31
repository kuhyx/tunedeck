import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_covers/tunedeck_covers.dart';

const _red = Color(0xFFFF0000);
const _black = Color(0xFF000000);

List<int> _box(String name, List<int> content, {bool wide = false}) {
  final head = ByteData(wide ? 16 : 8)
    ..setUint32(0, wide ? 1 : 8 + content.length);
  if (wide) head.setUint64(8, 16 + content.length);
  final bytes = head.buffer.asUint8List()..setAll(4, name.codeUnits);
  return [...bytes, ...content];
}

/// An .m4a like the downloads: audio first, then the tags.
List<int> _m4a(List<int>? cover, {bool wide = false}) => [
  ..._box('ftyp', 'M4A '.codeUnits),
  ..._box('mdat', List.filled(99, 7), wide: wide),
  ..._box('moov', [
    ..._box('mvhd', List.filled(20, 0)),
    ..._box(
      'udta',
      _box('meta', [
        0, 0, 0, 0, //
        ..._box('hdlr', List.filled(25, 0)),
        ..._box('ilst', [
          ..._box('©nam', _box('data', [0, 0, 0, 1, 0, 0, 0, 0, 65])),
          if (cover != null)
            ..._box('covr', _box('data', [0, 0, 0, 13, 0, 0, 0, 0, ...cover])),
        ]),
      ]),
    ),
  ]),
];

/// A [width] x [height] red picture with a black bar at the top and bottom.
Future<Uint8List> _barred(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final bar = height / 8;
  ui.Canvas(recorder)
    ..drawColor(_black, BlendMode.src)
    ..drawRect(
      Rect.fromLTRB(0, bar, width.toDouble(), height - bar),
      Paint()..color = _red,
    );
  final image = await recorder.endRecording().toImage(width, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

Future<ui.Image> _decode(Uint8List bytes) async =>
    firstFrame(await ui.instantiateImageCodec(bytes));

Future<Set<int>> _colors(ui.Image image) async {
  final data = await image.toByteData();
  return {
    for (var i = 0; i < data!.lengthInBytes; i += 4) data.getUint32(i), // RGBA
  };
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('covers_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  String file(String name, List<int> bytes) =>
      (File('${dir.path}/$name')..writeAsBytesSync(bytes)).path;

  group('embeddedCover', () {
    test('finds the cover after the audio, also past a 64-bit box', () async {
      for (final wide in [false, true]) {
        final path = file('a.m4a', _m4a([1, 2, 3], wide: wide));
        expect(await embeddedCover(path), [1, 2, 3]);
      }
    });

    test('is null without a cover and for other files', () async {
      expect(await embeddedCover(file('b.m4a', _m4a(null))), isNull);
      expect(await embeddedCover(file('empty.m4a', _m4a([]))), isNull);
      expect(await embeddedCover(file('c.mp3', List.filled(500, 73))), isNull);
      expect(await embeddedCover(file('d.m4a', const [])), isNull);
      final cut = _m4a([1, 2, 3])..length -= 2;
      expect(await embeddedCover(file('e.m4a', cut)), isNull);
    });
  });

  test('coverFile writes the square without bars, keeps the last 3', () async {
    final song = file('a.m4a', _m4a(await _barred(480, 360)));
    late Uri uri;
    for (var i = 0; i < 5; i++) {
      uri = (await coverFile(song, temp: dir))!;
    }
    final image = await _decode(File.fromUri(uri).readAsBytesSync());
    expect((image.width, image.height), (270, 270));
    expect(await _colors(image), {0xFF0000FF});
    expect(Directory('${dir.path}/covers').listSync(), hasLength(3));
  });

  test('coverFile keeps other shapes and undecodable covers', () async {
    final square = file('s.m4a', _m4a(await _barred(80, 80)));
    final uri = (await coverFile(square, temp: dir))!;
    final image = await _decode(File.fromUri(uri).readAsBytesSync());
    expect((image.width, image.height), (80, 80));
    final odd = file('odd.m4a', _m4a([1, 2, 3]));
    final raw = (await coverFile(odd, temp: dir))!;
    expect(File.fromUri(raw).readAsBytesSync(), [1, 2, 3]);
  });

  test('coverFile is null when there is nothing to show', () async {
    expect(await coverFile('${dir.path}/gone.m4a', temp: dir), isNull);
    expect(await coverFile(file('n.m4a', _m4a(null)), temp: dir), isNull);
  });

  group('CoverImage', () {
    const none = Text('none', textDirection: TextDirection.ltr);

    // Each file read and the decoding finish outside the fake clock, one
    // step per round.
    Future<void> show(WidgetTester tester, Widget cover) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: SizedBox.square(dimension: 50, child: cover)),
        ),
      );
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 3)),
        );
        await tester.pump();
      }
    }

    Iterable<ui.Image> drawn(WidgetTester tester) => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .map((raw) => raw.image)
        .nonNulls;

    testWidgets('shows the cover in the file with no network', (tester) async {
      final png = await tester.runAsync(() => _barred(480, 360));
      final path = file('a.m4a', _m4a(png));
      // Every web request fails in widget tests (HTTP 400).
      for (final onTop in [false, true]) {
        await show(
          tester,
          CoverImage(
            path: path,
            url: 'https://i.invalid/x.jpg',
            webOnTop: onTop,
            fallback: none,
          ),
        );
        expect(drawn(tester).single.width, 270);
        expect(find.text('none'), findsNothing);
      }
    });

    testWidgets('falls back without a cover anywhere', (tester) async {
      final bare = file('b.m4a', _m4a(null));
      for (final (path, url, onTop) in [
        (null, null, false),
        (null, 'https://i.invalid/x.jpg', false),
        (bare, null, false),
        (bare, 'https://i.invalid/x.jpg', false),
        (bare, 'https://i.invalid/x.jpg', true),
      ]) {
        await show(
          tester,
          CoverImage(path: path, url: url, webOnTop: onTop, fallback: none),
        );
        expect(find.text('none'), findsOneWidget, reason: '$path $url $onTop');
      }
    });
  });
}
