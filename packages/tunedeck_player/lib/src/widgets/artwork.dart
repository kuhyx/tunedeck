/// Square cover art with a placeholder for missing / failing images.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Rounded cover art; falls back to a music-note tile.
class Artwork extends StatelessWidget {
  /// Shows [url] at [size] (or filling the parent when `null`).
  const new({required this.url, this.size, this.radius, super.key});

  /// Image URL.
  final String? url;

  /// Edge length.
  final double? size;

  /// Corner radius, defaults to [AppRadius.sm].
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(Icons.music_note, color: scheme.onSurfaceVariant),
      ),
    );
    final url = this.url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius ?? AppRadius.sm),
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}
