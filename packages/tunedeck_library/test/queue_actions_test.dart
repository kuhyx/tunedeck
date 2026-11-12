import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';
import 'support/rows.dart';

/// Records what the sheet's queue entries asked for.
class _Queue {
  final List<String> calls = [];
  BuildContext? radioContext;

  QueueActions wrap(Widget child, {bool radio = true}) => QueueActions(
    playNext: (t) async => calls.add('next:${t.videoId}'),
    addToQueue: (t) async => calls.add('add:${t.videoId}'),
    startRadio: radio
        ? (context, t) async {
            radioContext = context;
            calls.add('radio:${t.videoId}');
          }
        : null,
    child: child,
  );
}

Future<FlakyBackend> _pump(
  WidgetTester tester,
  _Queue? queue, {
  bool radio = true,
  bool everything = false,
}) async {
  final b = FlakyBackend();
  final app = MaterialApp(
    theme: buildDarkTheme(),
    home: Scaffold(
      body: TrackTile(
        backend: b,
        track: b.tracks[2],
        onPlay: () {},
        onRemove: everything ? () {} : null,
        onPlayTracks: everything ? (_, _) {} : null,
      ),
    ),
  );
  await tester.pumpWidget(queue == null ? app : queue.wrap(app, radio: radio));
  await tester.pump();
  return b;
}

void main() {
  testWidgets('no QueueActions above: no queue entries', (tester) async {
    await _pump(tester, null);
    await openMenu(tester);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    expect(find.bySemanticsLabel('Play next'), findsNothing);
    expect(find.bySemanticsLabel('Add to queue'), findsNothing);
    expect(find.bySemanticsLabel('Start radio'), findsNothing);
  });

  testWidgets('Play next / Add to queue reach the app and confirm', (
    tester,
  ) async {
    final q = _Queue();
    await _pump(tester, q);
    await openMenu(tester);
    await tester.tap(find.bySemanticsLabel('Play next'));
    await tester.pumpAndSettle();
    expect(q.calls, ['next:fake-3']);
    expect(find.text('Playing "Fake song 3" next'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10)); // toast gone
    await tester.pumpAndSettle();
    await openMenu(tester);
    await tester.tap(find.bySemanticsLabel('Add to queue'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(q.calls.last, 'add:fake-3');
    expect(find.text('Added "Fake song 3" to the queue'), findsOneWidget);
  });

  testWidgets('Start radio hands the screen context to the app', (
    tester,
  ) async {
    final q = _Queue();
    await _pump(tester, q);
    await openMenu(tester);
    await tester.tap(find.bySemanticsLabel('Start radio'));
    await tester.pumpAndSettle();
    expect(q.calls, ['radio:fake-3']);
    expect(q.radioContext!.mounted, isTrue); // the row, not the closed sheet
    final w = tester.widget<QueueActions>(find.byType(QueueActions));
    expect(w.updateShouldNotify(w), isFalse);
  });

  testWidgets('no radio (no YouTube radio on this host): entry hidden', (
    tester,
  ) async {
    await _pump(tester, _Queue(), radio: false);
    await openMenu(tester);
    expect(find.bySemanticsLabel('Add to queue'), findsOneWidget);
    expect(find.bySemanticsLabel('Start radio'), findsNothing);
  });

  testWidgets('every entry on a short screen scrolls, no overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, _Queue(), everything: true);
    await openMenu(tester);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.bySemanticsLabel('Go to channel'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.bySemanticsLabel('Go to channel'), findsOneWidget);
  });
}
