/// Position slider plus elapsed / total labels.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/widgets/segment_marks.dart';

/// `m:ss` / `h:mm:ss`.
String formatDuration(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = two(d.inSeconds.remainder(60));
  return h > 0 ? '$h:${two(m)}:$s' : '$m:$s';
}

/// Seek bar bound to [PlayerController.position]; arrow keys move it.
class SeekBar extends StatelessWidget {
  /// Creates a seek bar.
  const new({required this.controller, super.key});

  /// The player.
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return ListenableBuilder(
      // Segments arrive after the item starts: rebuild for them too.
      listenable: Listenable.merge([controller.position, controller.sponsor]),
      builder: (context, _) {
        final pos = controller.position.value;
        final live = controller.current?.live ?? false;
        final total = controller.duration ?? Duration.zero;
        final max = total.inMilliseconds.toDouble();
        final value = pos.inMilliseconds.clamp(0, max).toDouble();
        final segments = controller.sponsor.segments;
        final slider = Slider(
          value: max == 0 ? 0 : value,
          max: max == 0 ? 1 : max,
          label: formatDuration(pos),
          semanticFormatterCallback: (v) =>
              formatDuration(Duration(milliseconds: v.round())),
          onChanged: max == 0 || live
              ? null
              : (v) => controller.seek(Duration(milliseconds: v.round())),
        );
        return Column(
          children: [
            if (segments.isEmpty)
              slider
            else
              SegmentMarks(segments: segments, total: total, child: slider),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(formatDuration(pos), style: muted),
                // textgate: a red live dot instead of the word.
                if (live)
                  Icon(
                    Icons.circle,
                    key: const ValueKey('seek-live'),
                    size: AppSpacing.md,
                    color: Theme.of(context).colorScheme.error,
                    semanticLabel: 'Live',
                  )
                else
                  Text(formatDuration(total), style: muted),
              ],
            ),
          ],
        );
      },
    );
  }
}
