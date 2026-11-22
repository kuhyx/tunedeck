/// Optimistic like / unlike heart.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/feedback_text.dart';

/// Heart that flips immediately and rolls back if `rateSong` fails.
class LikeButton extends StatefulWidget {
  /// Creates the button; [initiallyLiked] falls back to `track.liked`.
  const new({
    required this.backend,
    required this.track,
    this.initiallyLiked,
    this.onChanged,
    super.key,
  });

  /// Where the rating is sent.
  final Backend backend;

  /// The track being rated.
  final Track track;

  /// Starting state; null means "use `track.liked`, else not liked".
  final bool? initiallyLiked;

  /// Called with the new state after a successful rating.
  final ValueChanged<bool>? onChanged;

  @override
  State<LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<LikeButton> {
  late bool _liked = widget.initiallyLiked ?? widget.track.liked ?? false;

  Future<void> _toggle() async {
    final previous = _liked;
    setState(() => _liked = !previous);
    try {
      await widget.backend.rateSong(
        widget.track.videoId,
        previous ? Rating.indifferent : Rating.like,
      );
      widget.onChanged?.call(!previous);
    } on BackendException catch (e, s) {
      reportBreak(e, s, where: 'like_button');
      if (!mounted) {
        return;
      }
      setState(() => _liked = previous);
      showError(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: _liked ? 'Unlike' : 'Like',
    onPressed: _toggle,
    icon: Icon(
      _liked ? Icons.favorite : Icons.favorite_border,
      semanticLabel: _liked ? 'Unlike' : 'Like',
    ),
    color: _liked ? Theme.of(context).colorScheme.primary : null,
  );
}
