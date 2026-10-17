import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/harness.dart';

SponsorSegment _off(int from, int to) => SponsorSegment(
  category: SponsorCategory.musicOfftopic,
  action: SegmentAction.skip,
  start: Duration(seconds: from),
  end: Duration(seconds: to),
  uuid: 'off-$from-$to',
);

void main() {
  late Rig rig;
  late List<SkipEvent> skips;

  // Built inside the body: see sponsor_test.dart (fake-async zone).
  void testRig(
    String name,
    List<SponsorSegment> segs,
    Future<void> Function(WidgetTester) body,
  ) => testWidgets(name, (tester) async {
    rig = Rig();
    addTearDown(rig.dispose);
    skips = [];
    final sub = rig.controller.sponsor.skips.listen(skips.add);
    addTearDown(sub.cancel);
    rig.backend.segments['fake-1'] = segs;
    await rig.playAll(tester);
    await body(tester);
  });

  Duration s(int sec) => Duration(seconds: sec);

  testRig('overlapping skips are one seek and one notice', [
    _off(10, 20),
    _off(15, 30),
    _off(28, 40),
  ], (tester) async {
    rig.engine.emitPosition(s(11));
    expect(rig.engine.seeks, [s(40)]);
    // The landing and the ticks after it must not announce the others.
    rig.engine.emitPosition(s(40));
    rig.engine.emitPosition(s(41));
    expect(rig.engine.seeks, [s(40)]);
    await tester.pump();
    expect(skips, hasLength(1));
  });

  testRig('landing short of the end re-seeks without a second notice', [
    _off(10, 40),
  ], (tester) async {
    rig.engine.emitPosition(s(12));
    expect(rig.engine.seeks, [s(40)]);
    // The player says it is at the target, then settles on a keyframe
    // before it: inside the segment again.
    rig.engine.emitPosition(s(40));
    rig.engine.emitPosition(s(38));
    expect(rig.engine.seeks, [s(40), s(40)]);
    await tester.pump();
    expect(skips, hasLength(1));
    // A lagging tick right after the first seek is still ignored.
    rig.engine.emitPosition(s(41));
    rig.engine.emitPosition(s(42));
    await tester.pump();
    expect(skips, hasLength(1));
  });

  testRig('a player that never lands past the end gives up quietly', [
    _off(10, 40),
  ], (tester) async {
    rig.engine.emitPosition(s(12));
    for (var i = 0; i < 20; i++) {
      rig.engine.emitPosition(s(40));
      rig.engine.emitPosition(s(38));
    }
    await tester.pump();
    expect(skips, hasLength(1));
    expect(rig.engine.seeks.length, lessThanOrEqualTo(4));
  });
}
