/// Downloads search box (query language), sort menu + direction, kind chips.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_local/src/downloads_view.dart';
import 'package:tunedeck_local/src/query_values.dart';

/// One query of each kind: a tap types it into the box.
const _filters = ['size>100M', 'src:rss', 'dur<10m', 'added<7d', 'artist:'];

/// Search field, sort controls and the kind chips over the list.
class DownloadsToolbar extends StatelessWidget {
  /// Creates the toolbar.
  const new({
    required this.controller,
    required this.view,
    required this.errors,
    required this.onChanged,
    this.leading,
    this.kindChips = DownloadKind.values,
    super.key,
  });

  /// Leads the kind chips (the in-progress chip), when set.
  final Widget? leading;

  /// The kinds offered as filter chips.
  final List<DownloadKind> kindChips;

  /// The search box (owned by the screen so a restored view can fill it).
  final TextEditingController controller;

  /// The current view.
  final DownloadsView view;

  /// The query's parse errors, shown under the box.
  final List<String> errors;

  /// Called with the changed view.
  final ValueChanged<DownloadsView> onChanged;

  void _toggle(DownloadKind k) {
    final kinds = {...view.kinds};
    if (!kinds.remove(k)) kinds.add(k);
    onChanged(view.copyWith(kinds: kinds));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.sm,
      AppSpacing.sm,
      0,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                onChanged: (q) => onChanged(view.copyWith(query: q)),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search',
                  errorText: errors.isEmpty ? null : errors.join('\n'),
                  errorMaxLines: 4,
                  suffixIcon: controller.text.isEmpty
                      ? PopupMenuButton<String>(
                          tooltip: 'Filters',
                          icon: const Icon(
                            Icons.filter_alt_outlined,
                            semanticLabel: 'Query filters',
                          ),
                          onSelected: (q) {
                            controller.text = q;
                            onChanged(view.copyWith(query: q));
                          },
                          itemBuilder: (_) => [
                            for (final q in _filters)
                              PopupMenuItem(value: q, child: Text(q)),
                          ],
                        )
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(
                            Icons.clear,
                            semanticLabel: 'Clear search',
                          ),
                          onPressed: () {
                            controller.clear();
                            onChanged(view.copyWith(query: ''));
                          },
                        ),
                ),
              ),
            ),
            PopupMenuButton<DownloadSort>(
              // One word; Material's default would be "Show menu".
              tooltip: 'Sort',
              icon: const Icon(Icons.sort, semanticLabel: 'Sort'),
              onSelected: (s) => onChanged(view.copyWith(sort: s)),
              itemBuilder: (_) => [
                for (final s in DownloadSort.values)
                  CheckedPopupMenuItem(
                    value: s,
                    checked: s == view.sort,
                    child: Text(s.label),
                  ),
              ],
            ),
            IconButton(
              tooltip: view.desc ? 'Descending' : 'Ascending',
              icon: Icon(
                view.desc ? Icons.arrow_downward : Icons.arrow_upward,
                semanticLabel: view.desc ? 'Descending' : 'Ascending',
              ),
              onPressed: () => onChanged(view.copyWith(desc: !view.desc)),
            ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Row(
            children: [
              if (leading case final chip?)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: chip,
                ),
              for (final k in kindChips)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: FilterChip(
                    label: Text(k.label),
                    selected: view.kinds.contains(k),
                    onSelected: (_) => _toggle(k),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
