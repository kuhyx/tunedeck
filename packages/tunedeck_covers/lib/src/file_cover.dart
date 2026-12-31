/// A downloaded song's own cover as an [ImageProvider].
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:tunedeck_covers/src/embedded_cover.dart';

/// The cover inside the audio file at [path]; an image error when it has none.
@immutable
class FileCover extends ImageProvider<FileCover> {
  /// Reads the cover of the file at [path].
  const new(this.path);

  /// The audio file.
  final String path;

  @override
  Future<FileCover> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(FileCover key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(_load(decode));

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    try {
      final bytes = await embeddedCover(path);
      if (bytes == null) throw StateError('no cover in $path');
      final codec = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
      return ImageInfo(image: await withoutBars(await firstFrame(codec)));
    } on Object {
      // A failed load must not stay cached: the file may be replaced.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is FileCover && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// The still picture in [codec], which is disposed.
Future<ui.Image> firstFrame(ui.Codec codec) async {
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// YouTube's 4:3 cover holds the 16:9 picture between two black bars: this
/// returns the square in its middle, without them. Other shapes stay as they
/// are. Takes over [image].
Future<ui.Image> withoutBars(ui.Image image) async {
  if (image.width * 3 != image.height * 4) return image;
  final side = image.height * 3 ~/ 4;
  final size = ui.Size.square(side.toDouble());
  final middle = ui.Offset(image.width / 2, image.height / 2);
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    image,
    ui.Rect.fromCenter(center: middle, width: size.width, height: size.height),
    ui.Offset.zero & size,
    ui.Paint(),
  );
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(side, side);
  } finally {
    picture.dispose();
    image.dispose();
  }
}
