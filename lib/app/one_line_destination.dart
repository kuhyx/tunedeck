import 'package:flutter/material.dart';

/// NavigationBar clamps label text scaling at this factor itself.
const double _maxLabelScale = 1.3;

/// A [NavigationDestination] whose label never wraps.
///
/// Six tabs on a 412 dp phone leave ~68 dp per label, and "Downloads" broke
/// into "Download / s" on the Pixel. The label is a bare `String` inside the
/// bar's own `Text`, so this shrinks the text scale it sees until the label
/// fits its cell on one line; labels that already fit are left untouched.
class OneLineDestination extends StatelessWidget {
  /// Wraps [destination].
  const new(this.destination, {super.key});

  /// The destination shown.
  final NavigationDestination destination;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final media = MediaQuery.of(context);
      final scaler = media.textScaler.clamp(maxScaleFactor: _maxLabelScale);
      final painter = TextPainter(
        text: TextSpan(
          text: destination.label,
          style: Theme.of(context).textTheme.labelMedium,
        ),
        textDirection: Directionality.of(context),
        maxLines: 1,
      );
      double widthAt(double scale) =>
          (painter
                ..textScaler = TextScaler.linear(scale)
                ..layout())
              .width;
      // A hair under the cell width: sub-pixel rounding must not re-wrap it.
      final room = constraints.maxWidth - 1;
      var scale = scaler.scale(1);
      var width = widthAt(scale);
      final fits = width <= room;
      // Letter spacing does not scale with the text, so one proportional
      // step can fall just short; a few slightly-overshooting steps settle.
      for (var i = 0; i < 4 && width > room; i++) {
        scale *= room / width * 0.98;
        width = widthAt(scale);
      }
      painter.dispose();
      final fitted = fits ? scaler : TextScaler.linear(scale);
      return MediaQuery(
        data: media.copyWith(textScaler: fitted),
        child: destination,
      );
    },
  );
}
