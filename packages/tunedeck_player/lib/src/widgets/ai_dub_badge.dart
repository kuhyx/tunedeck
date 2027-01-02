/// The "AI dub" tag on a track whose only audio was an AI voice-over.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Same shape as the library's LIVE tag, in the warning tone: it needs
/// attention, it is not a failure.
class AiDubBadge extends StatelessWidget {
  /// Creates the badge.
  const new({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(right: AppSpacing.sm),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xs,
      children: [
        AppDot(tone: AppTone.warning),
        Flexible(child: Text('Dubbed')),
      ],
    ),
  );
}

/// [title] (one line, ellipsised), led by an [AiDubBadge] when [aiDub].
class BadgedTitle extends StatelessWidget {
  /// Creates the row.
  const new(this.title, {required this.aiDub, this.style, super.key});

  /// The text.
  final String title;

  /// Whether to lead with the badge.
  final bool aiDub;

  /// Text style.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (aiDub) const AiDubBadge(),
      Flexible(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
    ],
  );
}
