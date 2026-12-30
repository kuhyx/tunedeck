/// The sort / filter chips above search results: "Label: choice" opens a menu.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/src/icon_state.dart';
import 'package:tunedeck_library/src/search_arrange.dart';

/// One chip showing "[label]: current choice"; tapping lists [options].
class OptionMenu<T> extends StatelessWidget {
  /// Creates the chip; [options] pairs each value with its menu text.
  const new({
    required this.semanticLabel,
    required this.icon,
    required this.options,
    required this.value,
    required this.onChanged,
    super.key,
  });

  /// What the chip sets ("Sort"): spoken only, and the chip's test key
  /// `option-menu-<semanticLabel>`. The painted cue is [icon].
  final String semanticLabel;

  /// Glyph naming what the chip sets.
  final IconData icon;

  /// Every choice, in menu order.
  final List<(T, String)> options;

  /// The current choice.
  final T value;

  /// Called with the picked choice (not when the current one is re-picked).
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = options.indexWhere((o) => o.$1 == value);
    return Padding(
      key: ValueKey('option-menu-$semanticLabel'),
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: AppMenuField<int>.small(
        // textgate: the one-word setting name ("Sort") as the tooltip; the
        // field paints the current choice, never this word.
        tooltip: semanticLabel,
        icon: Icon(icon, semanticLabel: semanticLabel),
        on: current != 0,
        initialValue: current,
        items: [
          for (final (i, (_, text)) in options.indexed)
            DropdownMenuItem(value: i, child: Text(text)),
        ],
        onChanged: (i) {
          if (i != current) onChanged(options[i!].$1);
        },
      ),
    );
  }
}

/// A horizontally scrolling row of [OptionMenu]s.
class OptionRow extends StatelessWidget {
  /// Creates the row.
  const new({required this.children, super.key});

  /// The chips.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
    child: Row(children: children),
  );
}

/// Rows were found, but the local minimums hide every one of them.
class NoLocalMatch extends StatelessWidget {
  /// Creates the empty state.
  const new({super.key});

  @override
  Widget build(BuildContext context) => const IconState(
    icon: Icons.filter_alt_off,
    semanticLabel: 'No loaded result matches',
  );
}

/// "Any" plus "N+" for each threshold.
List<(int?, String)> minimumOptions(
  List<int> thresholds,
  String Function(int) fmt,
) => [(null, 'Any'), for (final n in thresholds) (n, '${fmt(n)}+')];

/// YouTube's length buckets ("Any" first).
const List<(YoutubeDuration?, String)> durationOptions = [
  (null, 'Any'),
  (YoutubeDuration.short, 'Under 4 min'),
  (YoutubeDuration.medium, '4-20 min'),
  (YoutubeDuration.long, 'Over 20 min'),
];

/// The local chips over loaded rows: order (from [orders]), length when
/// [withLength], and the views / comments minimums when [withComments].
List<Widget> localMenus(
  LocalView view,
  ValueChanged<LocalView> onChanged, {
  required List<LocalOrder> orders,
  bool withLength = false,
  bool withComments = false,
}) => [
  OptionMenu<LocalOrder>(
    semanticLabel: 'Arrange',
    icon: Icons.swap_vert,
    options: [for (final o in orders) (o, o.label)],
    value: view.order,
    onChanged: (o) => onChanged(view.copy(order: o)),
  ),
  if (withLength)
    OptionMenu<YoutubeDuration?>(
      semanticLabel: 'Length',
      icon: Icons.schedule,
      options: durationOptions,
      value: view.duration,
      onChanged: (d) => onChanged(view.copy(duration: (d,))),
    ),
  OptionMenu<int?>(
    semanticLabel: 'Views',
    icon: Icons.visibility,
    options: minimumOptions(const [1000, 10000, 100000, 1000000], formatCount),
    value: view.minViews,
    onChanged: (n) => onChanged(view.copy(minViews: (n,))),
  ),
  if (withComments)
    OptionMenu<int?>(
      semanticLabel: 'Comments',
      icon: Icons.comment,
      options: minimumOptions(const [10, 100, 1000, 10000], formatCount),
      value: view.minComments,
      onChanged: (n) => onChanged(view.copy(minComments: (n,))),
    ),
];
