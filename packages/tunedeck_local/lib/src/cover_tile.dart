/// A cover tile for a `FitGrid` cell, and the one-screen refreshable body.
library;

import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// The style of a [CoverTile]'s title.
TextStyle? coverTitleStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyLarge;

/// Height under a [CoverTile]'s cover: two title lines in the text scale.
double coverLabelHeight(BuildContext context) {
  final painter = TextPainter(
    // Never painted: two lines of a digit measure the line height (the
    // painter's height is line metrics, not glyph shape).
    text: TextSpan(text: '0\n0', style: coverTitleStyle(context)),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 2,
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height + AppSpacing.xs;
}

/// Square [cover] with a two-line [title] under it; fills its grid cell.
class CoverTile extends StatelessWidget {
  /// Creates a tile.
  const new({
    required this.cover,
    required this.title,
    required this.labelHeight,
    required this.onTap,
    this.onLongPress,
    this.badge,
    this.selected = false,
    super.key,
  });

  /// The square image.
  final Widget cover;

  /// The caption.
  final String title;

  /// Space under the cover, from [coverLabelHeight].
  final double labelHeight;

  /// Main action.
  final VoidCallback onTap;

  /// Secondary action: a sheet, or selection.
  final VoidCallback? onLongPress;

  /// Leads the title, when set.
  final Widget? badge;

  /// Draws a check over the cover.
  final bool selected;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      label: title,
      button: true,
      selected: selected,
      child: LayoutBuilder(
        builder: (context, box) {
          final side = math.min(box.maxWidth, box.maxHeight - labelHeight);
          return Stack(
            children: [
              ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: SizedBox.square(
                        dimension: side,
                        child: _cover(context),
                      ),
                    ),
                    Expanded(child: _label(context)),
                  ],
                ),
              ),
              Positioned.fill(
                child: AppTap(
                  onTap: onTap,
                  onLongPress: onLongPress,
                  child: const SizedBox.expand(),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _cover(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final art = AppPhoto(child: cover);
    if (!selected) return art;
    // A badge on its own fill: a tint over the art lost the icon.
    return AppCard(
      selected: true,
      padding: EdgeInsets.zero,
      child: Stack(
        fit: StackFit.expand,
        children: [
          art,
          Center(
            child: AppCard(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: Icon(Icons.check_circle, color: scheme.primary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ?badge,
        Flexible(
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: coverTitleStyle(context),
          ),
        ),
      ],
    ),
  );
}

/// [icon] on a tinted square: the cover of anything without artwork.
Widget iconCover(BuildContext context, IconData icon) {
  final scheme = Theme.of(context).colorScheme;
  return ColoredBox(
    color: scheme.surfaceContainerHighest,
    child: Center(child: Icon(icon, color: scheme.onSurfaceVariant)),
  );
}

/// [child] one viewport tall: pull-to-refresh works, nothing scrolls.
Widget fitRefresh({
  required Future<void> Function() onRefresh,
  required Widget child,
}) => RefreshIndicator(
  onRefresh: onRefresh,
  child: LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: SizedBox(height: box.maxHeight, child: child),
    ),
  ),
);
