/// Small pieces shared by the search tabs and the channel tabs.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_library/src/icon_state.dart';

/// The "type something" state of an empty search.
class SearchPrompt extends StatelessWidget {
  /// Creates the prompt.
  const new({super.key});

  @override
  Widget build(BuildContext context) => const IconState(
    icon: Icons.search,
    semanticLabel: 'Type a song, artist or video to start.',
  );
}

/// A horizontal row of one-of-many [ChoiceChip]s, one per enum value.
class FilterChips<T extends Enum> extends StatelessWidget {
  /// Creates the row.
  const new({
    required this.values,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// Every choice, in order; labelled by capitalised name.
  final List<T> values;

  /// The current choice.
  final T selected;

  /// Called with the tapped choice.
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.sm,
    ),
    child: Row(
      children: [
        for (final v in values)
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: ChoiceChip(
              label: Text(v.name[0].toUpperCase() + v.name.substring(1)),
              selected: v == selected,
              onSelected: (_) => onSelected(v),
            ),
          ),
      ],
    ),
  );
}

/// Keeps an offscreen tab's state so switching tabs does not reload it.
class TabKeepAlive extends StatefulWidget {
  /// Wraps [child].
  const new({required this.child, super.key});

  /// The tab page.
  final Widget child;

  @override
  State<TabKeepAlive> createState() => _TabKeepAliveState();
}

class _TabKeepAliveState extends State<TabKeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
