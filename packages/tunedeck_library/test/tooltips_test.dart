import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_library/src/paging_footer.dart';
import 'package:tunedeck_library/src/search_menus.dart';

import 'support/harness.dart';

/// textgate: a tooltip is one word (no whitespace or sentence punctuation).
final _oneWord = RegExp(r'^[^\s.!?,;:]{1,20}$');

/// Every icon button and menu field on screen names its icon in one word.
void _expectOneWordTooltips(WidgetTester tester) {
  final tips = [
    for (final b in tester.widgetList<IconButton>(find.byType(IconButton)))
      b.tooltip,
    for (final m in tester.widgetList(
      find.byWidgetPredicate((w) => w is AppMenuField),
    ))
      (m as AppMenuField).tooltip,
  ];
  expect(tips, isNotEmpty);
  for (final t in tips) {
    expect(t, matches(_oneWord));
  }
}

void main() {
  testWidgets('error view: Retry named, Retry still spoken', (tester) async {
    await pumpApp(
      tester,
      BackendErrorView(error: StateError('boom'), onRetry: () {}),
    );
    expect(find.byTooltip('Retry'), findsOneWidget);
    // The copy button paints its own label, so a tooltip would repeat it.
    expect(find.byTooltip('Copy'), findsNothing);
    expect(find.bySemanticsLabel('Retry'), findsOneWidget);
    _expectOneWordTooltips(tester);
  });

  testWidgets('logged-out banner and paging footer', (tester) async {
    await pumpApp(tester, LoggedOutBanner(onLogin: () {}, semanticLabel: 'x'));
    expect(find.byTooltip('Login'), findsOneWidget);
    await pumpApp(
      tester,
      pagingFooter(
        error: null,
        hasNext: true,
        busy: false,
        plain: false,
        onLoad: () {},
      )!,
    );
    expect(find.byTooltip('More'), findsOneWidget);
    await pumpApp(
      tester,
      pagingFooter(
        error: networkDown,
        hasNext: true,
        busy: false,
        plain: true,
        onLoad: () {},
      )!,
    );
    expect(find.byTooltip('Retry'), findsOneWidget);
    expect(find.byTooltip('Copy'), findsOneWidget);
    _expectOneWordTooltips(tester);
  });

  testWidgets('search tabs are icon-only, so each names itself', (
    tester,
  ) async {
    await pumpApp(
      tester,
      SearchScreen(backend: FlakyBackend(), onPlayTracks: (_, _) {}),
    );
    expect(find.byTooltip('Music'), findsOneWidget);
    expect(find.byTooltip('YouTube'), findsOneWidget);
  });

  testWidgets('search option chip is named by its setting', (tester) async {
    await pumpApp(
      tester,
      OptionMenu<int>(
        semanticLabel: 'Views',
        icon: Icons.visibility,
        options: const [(0, 'Any'), (1, '1K+')],
        value: 0,
        onChanged: (_) {},
      ),
    );
    expect(find.byTooltip('Views'), findsOneWidget);
    _expectOneWordTooltips(tester);
  });

  testWidgets('track tile: long-press More shows the one-word tooltip', (
    tester,
  ) async {
    final b = FakeBackend();
    await pumpApp(
      tester,
      TrackTile(backend: b, track: b.tracks.first, onPlay: () {}),
    );
    expect(find.byTooltip('Like'), findsOneWidget);
    expect(find.bySemanticsLabel('Like'), findsOneWidget);
    _expectOneWordTooltips(tester);
    expect(find.text('More'), findsNothing);
    await tester.longPress(find.byTooltip('More'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('More'), findsOneWidget);
    // Let the tooltip's dismiss timer run out.
    await tester.pump(const Duration(seconds: 2));
  });
}
