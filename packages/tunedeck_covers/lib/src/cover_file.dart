/// A downloaded song's cover as a picture file, for the media notification.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:tunedeck_covers/src/embedded_cover.dart';
import 'package:tunedeck_covers/src/file_cover.dart';

/// Covers kept on disk: the system may still read the ones just replaced.
const _kept = 3;

/// With the screen off the engine may not draw; the plain cover does then.
const _drawLimit = Duration(seconds: 2);

/// Writes the cover inside the audio file at [path] to a new picture file and
/// returns its `file:` address; null when there is none (or no file system).
Future<Uri?> coverFile(String path, {Directory? temp}) async {
  try {
    final cover = await embeddedCover(path);
    if (cover == null) return null;
    final dir = Directory('${(temp ?? Directory.systemTemp).path}/covers');
    await dir.create(recursive: true);
    // A new name each time: Android caches the picture by its path.
    final file = File('${dir.path}/${DateTime.now().microsecondsSinceEpoch}');
    await file.writeAsBytes(await _withoutBars(cover));
    await _prune(dir);
    return file.uri;
  } on Object {
    return null; // a missing cover never gets in the way of the music
  }
}

Future<Uint8List> _withoutBars(Uint8List cover) async {
  try {
    return await _redraw(cover).timeout(_drawLimit);
  } on Object {
    return cover;
  }
}

Future<Uint8List> _redraw(Uint8List cover) async {
  final image = await withoutBars(
    await firstFrame(await ui.instantiateImageCodec(cover)),
  );
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return Uint8List.sublistView(png!);
  } finally {
    image.dispose();
  }
}

Future<void> _prune(Directory dir) async {
  final files = await dir.list().toList()
    ..sort((a, b) => b.path.compareTo(a.path)); // newest first
  for (final old in files.skip(_kept)) {
    await old.delete();
  }
}
