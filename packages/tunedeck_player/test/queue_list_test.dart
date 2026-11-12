import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_player/src/widgets/queue_list.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Rig rig;

  tearDown(() => rig.dispose());

  List<String> titles() => [
    for (final e in rig.controller.entries) e.item.title,
  ];
  String song(int i) => rig.backend.tracks[i].title;

  // Built inside the test body: stream callbacks then run in the fake-async
  // zone `tester.pump` flushes.
  Future<void> show(WidgetTester tester) async {
    rig = Rig();
    setSize(tester, const Size(500, 1200));
    await rig.playAll(tester);
    await tester.pumpWidget(
      app(
        ListenableBuilder(
          listenable: rig.controller,
          builder: (_, _) => CustomScrollView(
            slivers: [QueueSliver(controller: rig.controller)],
          ),
        ),
      ),
    );
  }

  Finder row(int natural) => find.byKey(
    ValueKey(rig.controller.entries.firstWhere((e) => e.index == natural).id),
  );

  testWidgets('rows are keyed by entry id; a tap jumps there', (tester) async {
    await show(tester);
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(5));
    await tester.tap(row(3));
    await tester.pump();
    expect(rig.controller.index, 3);
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget);
  });

  testWidgets('onReorderItem moves to the final position', (tester) async {
    await show(tester);
    final list = tester.widget<SliverReorderableList>(
      find.byType(SliverReorderableList),
    );
    list.onReorderItem!(0, 2);
    await tester.pump();
    expect(titles(), [song(1), song(2), song(0), song(3), song(4)]);
    list.onReorderItem!(4, 0);
    await tester.pump();
    expect(titles().first, song(4));
  });

  testWidgets('dragging a handle reorders the queue', (tester) async {
    await show(tester);
    final handle = find.byIcon(Icons.drag_handle).last;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -500));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(titles().last, isNot(song(4)));
    expect(titles(), contains(song(4)));
  });

  testWidgets('swiping a row away removes that entry', (tester) async {
    await show(tester);
    await tester.drag(row(2), const Offset(-480, 0));
    await tester.pumpAndSettle();
    expect(titles(), [song(0), song(1), song(3), song(4)]);
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(4));
  });

  testWidgets('the shuffled queue is shown in play order', (tester) async {
    await show(tester);
    await rig.controller.toggleShuffle();
    await tester.pump();
    final first = tester.getTopLeft(row(rig.controller.entries[1].index));
    final second = tester.getTopLeft(row(rig.controller.entries[2].index));
    expect(first.dy, lessThan(second.dy));
  });

  test('controller mirrors the editing API and radio state', () async {
    rig = Rig();
    final c = rig.controller;
    var notified = 0;
    c.addListener(() => notified++);
    await c.playItems(
      [YoutubeItem(rig.backend.tracks[0])],
      extender: (_) async => [],
      radioTag: 'RD',
    );
    await pumpEventQueue();
    expect(c.radioActive, isTrue);
    expect(c.radioTag, 'RD');
    await c.insertNext([YoutubeItem(rig.backend.tracks[1])]);
    await c.enqueue([YoutubeItem(rig.backend.tracks[2])]);
    await c.moveItem(2, 1);
    expect(titles(), [song(0), song(2), song(1)]);
    expect(c.playOrder, [0, 1, 2]);
    await c.removeAt(1);
    expect(titles(), [song(0), song(1)]);
    final radio = c.radioActiveStream.first;
    await c.playItems([YoutubeItem(rig.backend.tracks[3])]);
    expect(await radio, isFalse);
    expect(c.radioActive, isFalse);
    await c.restore(
      QueueSnapshot(
        items: [YoutubeItem(rig.backend.tracks[4])],
        index: 0,
        position: Duration.zero,
      ),
    );
    expect(c.current!.title, song(4));
    await pumpEventQueue();
    expect(notified, greaterThan(5));
  });
}
