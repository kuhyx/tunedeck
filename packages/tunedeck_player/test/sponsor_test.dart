import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'support/harness.dart';

SponsorSegment _seg(
  SponsorCategory c,
  int from,
  int to, {
  SegmentAction action = SegmentAction.skip,
  String? description,
}) => SponsorSegment(
  category: c,
  action: action,
  start: Duration(seconds: from),
  end: Duration(seconds: to),
  uuid: '${c.wire}-$from',
  description: description,
);

void main() {
  late Rig rig;
  var prefs = AppSettings.defaults;

  // The rig is built inside each test body: streams created in setUp live
  // outside the widget tester's fake-async zone and would never deliver.
  void testRig(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        prefs = AppSettings.defaults;
        rig = Rig(prefs: () => prefs);
        addTearDown(rig.dispose);
        await body(tester);
      });

  Future<void> play(WidgetTester tester, List<SponsorSegment> segs) async {
    rig.backend.segments['fake-1'] = segs;
    await rig.controller.playItems([
      for (final t in rig.backend.tracks) YoutubeItem(t),
    ]);
    await tester.pump();
  }

  testRig('skips an auto-skip segment once and reports it', (tester) async {
    final skips = <SkipEvent>[];
    final sub = rig.controller.sponsor.skips.listen(skips.add);
    addTearDown(sub.cancel);
    await play(tester, [_seg(SponsorCategory.sponsor, 10, 40)]);
    expect(rig.controller.sponsor.segments, hasLength(1));
    rig.engine.emitPosition(const Duration(seconds: 5));
    expect(rig.engine.seeks, isEmpty);
    rig.engine.emitPosition(const Duration(seconds: 11));
    expect(rig.engine.seeks, [const Duration(seconds: 40)]);
    // A lagging tick from before the seek landed does not skip twice.
    rig.engine.emitPosition(const Duration(seconds: 12));
    expect(rig.engine.seeks, hasLength(1));
    await tester.pump();
    expect(skips.single.segment.category, SponsorCategory.sponsor);
    // Seeking back into it after leaving skips it again...
    rig.engine.emitPosition(const Duration(seconds: 41));
    rig.engine.emitPosition(const Duration(seconds: 20));
    expect(rig.engine.seeks.last, const Duration(seconds: 40));
    // ...unless the user undid it: back to the start, then left alone.
    await rig.controller.sponsor.undo(skips.first);
    expect(rig.engine.seeks.last, const Duration(seconds: 10));
    rig.engine.emitPosition(const Duration(seconds: 15));
    expect(rig.engine.seeks.last, const Duration(seconds: 10));
  });

  testRig('a segment at 0:00 skips as soon as segments arrive', (tester) async {
    rig.engine.position = const Duration(seconds: 1);
    await play(tester, [_seg(SponsorCategory.intro, 0, 8)]);
    expect(rig.engine.seeks, [const Duration(seconds: 8)]);
  });

  testRig('mute segments mute instead of skipping, then unmute', (
    tester,
  ) async {
    await play(tester, [
      _seg(SponsorCategory.musicOfftopic, 10, 20, action: SegmentAction.mute),
    ]);
    rig.engine.emitPosition(const Duration(seconds: 12));
    expect(rig.engine.volume, 0);
    expect(rig.engine.seeks, isEmpty);
    rig.engine.emitPosition(const Duration(seconds: 13));
    rig.engine.emitPosition(const Duration(seconds: 21));
    expect(rig.engine.volumes, [0.0, 1.0]);
  });

  testRig('label-only categories, highlight and chapters', (tester) async {
    await play(tester, [
      _seg(SponsorCategory.exclusiveAccess, 0, 0, action: SegmentAction.full),
      _seg(
        SponsorCategory.chapter,
        0,
        30,
        action: SegmentAction.chapter,
        description: 'Part one',
      ),
      _seg(SponsorCategory.poiHighlight, 50, 50, action: SegmentAction.poi),
      _seg(SponsorCategory.filler, 60, 70, action: SegmentAction.full),
    ]);
    final s = rig.controller.sponsor;
    rig.engine.emitPosition(const Duration(seconds: 1));
    expect(rig.engine.seeks, isEmpty);
    expect(s.highlight?.start, const Duration(seconds: 50));
    expect(s.labelsAt(const Duration(seconds: 5)), [
      'Exclusive access',
      'Filler',
      'Part one',
    ]);
    expect(s.labelsAt(const Duration(seconds: 31)), [
      'Exclusive access',
      'Filler',
    ]);
    await s.jumpToHighlight();
    expect(rig.engine.seeks.last, const Duration(seconds: 50));
    prefs = prefs.copyWith(categories: {SponsorCategory.poiHighlight: false});
    expect(s.highlight, isNull);
  });

  testRig('switched-off categories and master switch are respected', (
    tester,
  ) async {
    prefs = prefs.copyWith(categories: {SponsorCategory.sponsor: false});
    await play(tester, [
      _seg(SponsorCategory.sponsor, 0, 10),
      _seg(SponsorCategory.outro, 100, 110),
    ]);
    rig.engine.emitPosition(const Duration(seconds: 2));
    expect(rig.engine.seeks, isEmpty);
    expect(
      rig.controller.sponsor.segments.single.category,
      SponsorCategory.outro,
    );
    prefs = prefs.copyWith(sponsorblock: false);
    rig.engine.emitPosition(const Duration(seconds: 101));
    expect(rig.engine.seeks, isEmpty);
    expect(rig.controller.sponsor.segments, isEmpty);
  });

  testRig('master switch off: no fetch until it is turned on', (tester) async {
    prefs = prefs.copyWith(sponsorblock: false);
    await play(tester, [_seg(SponsorCategory.intro, 0, 5)]);
    rig.engine.emitPosition(const Duration(seconds: 1));
    expect(rig.controller.sponsor.segments, isEmpty);
    prefs = prefs.copyWith(sponsorblock: true);
    rig.engine.emitPosition(const Duration(seconds: 2));
    await tester.pump();
    expect(rig.engine.seeks, [const Duration(seconds: 5)]);
  });

  testRig('a failing lookup never blocks playback', (tester) async {
    rig.backend.sponsorError = const BackendException(ErrorCode.network, 'x');
    await play(tester, [_seg(SponsorCategory.intro, 0, 5)]);
    rig.engine.emitPosition(const Duration(seconds: 1));
    expect(rig.engine.playing, isTrue);
    expect(rig.engine.seeks, isEmpty);
  });

  testRig('a new item drops the old segments and unmutes', (tester) async {
    await play(tester, [
      _seg(SponsorCategory.filler, 0, 50, action: SegmentAction.mute),
    ]);
    rig.engine.emitPosition(const Duration(seconds: 1));
    expect(rig.engine.volume, 0);
    await rig.controller.next();
    await tester.pump();
    expect(rig.engine.volume, 1);
    expect(rig.controller.sponsor.segments, isEmpty);
  });

  testRig('a stale answer for the previous item is ignored', (tester) async {
    final gate = Completer<void>();
    rig.backend.segmentsGate = gate.future;
    rig.backend.segments['fake-1'] = [_seg(SponsorCategory.intro, 0, 5)];
    await rig.controller.playItems([
      YoutubeItem(rig.backend.tracks[0]),
      YoutubeItem(rig.backend.tracks[1]),
    ]);
    await rig.controller.next();
    gate.complete();
    await tester.pump();
    expect(rig.controller.sponsor.segments, isEmpty);
  });

  testRig('local files with a video id get segments; RSS does not', (
    tester,
  ) async {
    rig.backend.segments['vid'] = [_seg(SponsorCategory.intro, 0, 5)];
    await rig.controller.playItems([
      const LocalItem(
        LocalTrack(
          path: '/m/vid.m4a',
          title: 'V',
          source: TrackSource.youtube,
          videoId: 'vid',
        ),
      ),
    ]);
    await tester.pump();
    expect(rig.controller.sponsor.segments, hasLength(1));
    expect(
      const EpisodeItem(
        Episode(guid: 'g', feedUrl: 'f', title: 't', audioUrl: 'u'),
      ).sponsorVideoId,
      isNull,
    );
  });

  testWidgets('no YouTube host: never asks', (tester) async {
    final r = Rig(youtube: false);
    addTearDown(r.dispose);
    r.backend.sponsorError = const BackendException(ErrorCode.internal, 'no');
    await r.controller.playItems([
      const LocalItem(
        LocalTrack(
          path: '/m/v.m4a',
          title: 'V',
          source: TrackSource.youtube,
          videoId: 'v',
        ),
      ),
    ]);
    await tester.pump();
    expect(r.backend.segmentCalls, isEmpty);
  });
}
