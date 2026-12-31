/// The name of the thing a page is about.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// The first row of a list, scrolling away with it: the page has no top bar.
class PageHeading extends StatelessWidget {
  /// Creates the heading.
  const new(this.title, {super.key});

  /// The name.
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.lg),
    child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
  );
}
