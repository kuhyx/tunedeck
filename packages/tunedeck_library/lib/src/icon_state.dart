/// Word-free empty / error placeholder (textgate: no visible text).
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// A large centred glyph standing in for an empty or error state.
///
/// [semanticLabel] is spoken only (screen readers); nothing is painted but
/// the icon, tinted [color] (muted by default).
class IconState extends StatelessWidget {
  /// Creates the placeholder.
  const new({
    required this.icon,
    required this.semanticLabel,
    this.color,
    super.key,
  });

  /// Glyph that carries the meaning.
  final IconData icon;

  /// Screen-reader wording; never painted.
  final String semanticLabel;

  /// Tint; `null` = the muted on-surface-variant colour.
  final Color? color;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Icon(
        icon,
        size: AppSpacing.xxl,
        color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        semanticLabel: semanticLabel,
      ),
    ),
  );
}
