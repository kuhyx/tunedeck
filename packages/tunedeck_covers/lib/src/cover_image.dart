/// A cover from the web and / or from the downloaded file.
library;

import 'package:flutter/widgets.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_covers/src/file_cover.dart';

/// Fills its parent with the cover inside the file at [path], the one at
/// [url], or [fallback] when neither loads.
class CoverImage extends StatelessWidget {
  /// Creates the image; [webOnTop] draws [url] over the file's cover.
  const new({
    required this.fallback,
    this.url,
    this.path,
    this.webOnTop = false,
    super.key,
  });

  /// Shown when there is no cover.
  final Widget fallback;

  /// Address of the cover, if it has one.
  final String? url;

  /// The downloaded audio file, if there is one.
  final String? path;

  /// The cover at [url] is the sharper one: it replaces the file's once it
  /// is there. Otherwise [url] is only asked when the file has no cover.
  final bool webOnTop;

  Widget _web(String? url, Widget failed) => url == null
      ? failed
      : Image.network(
          coverRoute(url),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => failed,
        );

  @override
  Widget build(BuildContext context) {
    final path = this.path;
    if (path == null) return _web(url, fallback);
    final file = Image(
      image: FileCover(path),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => webOnTop ? fallback : _web(url, fallback),
    );
    if (!webOnTop || url == null) return file;
    return Stack(
      fit: StackFit.expand,
      children: [file, _web(url, const SizedBox.shrink())],
    );
  }
}
