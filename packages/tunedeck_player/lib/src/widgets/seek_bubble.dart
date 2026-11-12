/// The pill shown over the artwork while double-tap seeking or scrubbing.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// An [icon] with a [label] and an optional smaller [detail] underneath.
class SeekBubble extends StatelessWidget {
  /// Creates the bubble.
  const new({required this.icon, required this.label, this.detail, super.key});

  /// Direction glyph.
  final IconData icon;

  /// Main text: the jump ("+10 s") or the scrub target time.
  final String label;

  /// Secondary text (the scrub speed).
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final detail = this.detail;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: scheme.onInverseSurface),
          Text(
            label,
            style: text.titleMedium?.copyWith(color: scheme.onInverseSurface),
          ),
          if (detail != null)
            Text(
              detail,
              style: text.labelSmall?.copyWith(color: scheme.onInverseSurface),
            ),
        ],
      ),
    );
  }
}
