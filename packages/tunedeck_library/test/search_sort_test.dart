import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

import 'support/harness.dart';
import 'support/search_sort_support.dart';

void main() {
  testWidgets('rows show views, channel and age; details add comments', (
    tester,
  ) async {
    final b = await youtubeFor(tester, 'Fake');
    // Details replace the search row's view count (fake-5: 5000 -> 5001).
    expect(find.text('Fake Artist'), findsNWidgets(5));
    expect(find.textContaining(RegExp('^5K views · .* ago · 3:05')), findsOne);
    expect(find.textContaining(' ago'), findsNWidgets(5));
    expect(find.textContaining('500 comments'), findsOneWidget);
    expect(b.calls.where((c) => c.startsWith('videoDetails:')), hasLength(5));
  });

  testWidgets('server sort and filters reload the search', (tester) async {
    final b = await youtubeFor(tester, 'Fake');
    await pick(tester, 'Sort: Relevance', 'View count');
    expect(titles(tester).first, 'Fake song 5');
    await pick(tester, 'Uploaded: Any', 'This week');
    await pick(tester, 'Length: Any', 'Over 20 min');
    expect(b.calls.where((c) => c.startsWith('searchYoutube:')), [
      'searchYoutube:Fake/videos',
      'searchYoutube:Fake/videos/sort=viewCount',
      'searchYoutube:Fake/videos/sort=viewCount/uploaded=week',
      'searchYoutube:Fake/videos/sort=viewCount/uploaded=week/duration=long',
    ]);
    expect(find.bySemanticsLabel('No results'), findsOneWidget);
    // Channels have no video options.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Channels'));
    await tester.pumpAndSettle();
    expect(menuChip('Sort'), findsNothing);
  });

  testWidgets('local arrange and minimums over loaded rows', (tester) async {
    final b = await youtubeFor(tester, 'Fake');
    final before = b.calls.length;
    await pick(tester, 'Arrange: As found', 'Most comments');
    expect(titles(tester), [
      'Fake song 2',
      'Fake song 4',
      'Fake song 5',
      'Fake song 1',
      'Fake song 3',
    ]);
    await pick(tester, 'Comments: Any', '100+');
    expect(titles(tester), ['Fake song 2', 'Fake song 4']);
    await pick(tester, 'Views: Any', '1M+');
    expect(find.bySemanticsLabel('No loaded result matches'), findsOneWidget);
    // Local changes never search again.
    expect(b.calls.skip(before), isEmpty);
  });

  testWidgets('scrolling loads the next page, deduped by id', (tester) async {
    final b = FlakyBackend()
      ..youtubePages = [
        Listing(items: [for (var i = 0; i < 20; i++) sortRow(i)], nextPage: 1),
        Listing(items: [sortRow(19), sortRow(20)]),
      ];
    await youtubeFor(tester, 'Fake', backend: b, size: const Size(800, 600));
    // Details are fetched for the rows on screen only, not the whole page.
    int asked() => b.calls.where((c) => c.startsWith('videoDetails:')).length;
    final firstScreen = asked();
    expect(firstScreen, inInclusiveRange(1, 12));
    expect(b.calls, isNot(contains('videoDetails:p-19')));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(asked(), greaterThan(firstScreen));
    expect(b.calls, contains('searchYoutube:Fake/videos/p1'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('P 20'), findsOneWidget);
    expect(find.text('P 19'), findsOneWidget);
    expect(b.calls.where((c) => c.startsWith('searchYoutube:')), hasLength(2));
  });

  testWidgets('view-count sort orders every loaded page, unknown last', (
    tester,
  ) async {
    Track r(String id, int? views) =>
        Track(videoId: id, title: id, viewCount: views);
    // YouTube honours code 3 per page only: page 2 holds the biggest hit.
    final b = FlakyBackend()
      ..youtubePages = [
        Listing(
          items: [r('a', 1700000), r('b', 1600000), r('none', null)],
          nextPage: 1,
        ),
        Listing(items: [r('c', 3200000), r('b', 1600000), r('d', 900)]),
      ];
    await youtubeFor(tester, 'Fake', backend: b);
    await pick(tester, 'Sort: Relevance', 'View count');
    // A short first page still pages in on its own (no "Load more" stop).
    expect(b.calls, contains('searchYoutube:Fake/videos/p1/sort=viewCount'));
    expect(titles(tester), ['c', 'a', 'b', 'd', 'none']);
    // At the very top nothing is anchored: page 2's biggest hit shows first
    // on screen (not hidden above 'a').
    final c = find.ancestor(
      of: find.text('c'),
      matching: find.byType(TrackTile),
    );
    final view = find.ancestor(of: c, matching: find.byType(Scrollable)).first;
    expect(tester.getRect(c).top, tester.getRect(view).top);
    // An explicit local order still wins (no lengths: ties keep found order).
    await pick(tester, 'Arrange: As found', 'Shortest');
    expect(titles(tester), ['a', 'b', 'none', 'c', 'd']);
  });

  testWidgets('upload-date sort puts the newest first, exact date if known', (
    tester,
  ) async {
    // Fixed dates around fake-1's exact upload (1 week before 2026).
    final at = DateTime.utc(2025, 12, 25);
    Track r(String id, DateTime? published) =>
        Track(videoId: id, title: id, published: published);
    // Relevance order, as YouTube answers code 2. `fake-1`'s row says "2
    // years" older than it is; its details carry the exact date.
    final b = FlakyBackend()
      ..youtubePages = [
        Listing(
          items: [
            r('six-months', at.subtract(const Duration(days: 182))),
            r('undated', null),
            r('fake-1', at.subtract(const Duration(days: 730))),
            r('day', at.add(const Duration(days: 30))),
          ],
          nextPage: 1,
        ),
        Listing(items: [r('week', at.add(const Duration(days: 7)))]),
      ];
    await youtubeFor(tester, 'Fake', backend: b);
    await pick(tester, 'Sort: Relevance', 'Upload date');
    expect(b.calls, contains('searchYoutube:Fake/videos/p1/sort=uploadDate'));
    expect(b.calls, contains('videoDetails:fake-1'));
    expect(titles(tester), ['day', 'week', 'fake-1', 'six-months', 'undated']);
  });

  testWidgets('on a phone a long channel name leaves the numbers whole', (
    tester,
  ) async {
    // The test font draws every glyph 1 em wide; real Roboto metrics (the
    // SDK's own copy) are what decide whether the line fits on the phone.
    await tester.runAsync(() async {
      final root = Platform.environment['FLUTTER_ROOT']!;
      final file = File(
        '$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      );
      final loader = FontLoader('Roboto')
        ..addFont(file.readAsBytes().then(ByteData.sublistView));
      await loader.load();
    });
    // Pixel 6a: 1080 x 2400 px at 2.625 = ~411 dp wide.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final b = FlakyBackend()
      ..youtubePages = [
        Listing(
          items: [
            Track(
              videoId: 'long',
              title: 'Some title',
              artists: const ['A Very Long Channel Name That Goes On And On'],
              viewCount: 1234567,
              published: DateTime.now().subtract(const Duration(days: 1100)),
              durationS: 3725,
            ),
          ],
        ),
      ];
    await youtubeFor(tester, 'Fake', backend: b, size: null);
    final stats = find.text('1.2M views · 3 years ago · 1:02:05');
    expect(stats, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(stats).didExceedMaxLines,
      isFalse,
    );
  });

  testWidgets('a rate limit stops further detail requests', (tester) async {
    final b = FlakyBackend()
      ..failures['videoDetails'] = const BackendException(
        ErrorCode.extractFailed,
        'HTTP Error 429: Too Many Requests',
      );
    await youtubeFor(tester, 'Fake', backend: b);
    final asked = b.calls.where((c) => c.startsWith('videoDetails:'));
    expect(asked.length, lessThan(5));
    expect(find.textContaining('comments'), findsNothing);
  });

  testWidgets('Music tab: views shown, local arrange and length', (
    tester,
  ) async {
    final b = FlakyBackend()
      ..musicRows = const [
        Track(videoId: 'a', title: 'A', viewCount: 10, durationS: 100),
        Track(videoId: 'b', title: 'B', viewCount: 300, durationS: 2000),
        Track(videoId: 'c', title: 'C', durationS: 600),
      ];
    await pumpApp(
      tester,
      SearchScreen(
        backend: b,
        onPlayTracks: (_, _) {},
        debounce: Duration.zero,
      ),
    );
    await tester.enterText(find.byType(TextField), 'x');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.textContaining('300 views'), findsOneWidget);
    // YouTube Music rows have no comments or dates: no such options.
    expect(menuChip('Comments'), findsNothing);
    await pick(tester, 'Arrange: As found', 'Most views');
    expect(titles(tester), ['B', 'A', 'C']);
    await pick(tester, 'Length: Any', '4-20 min');
    expect(titles(tester), ['C']);
    expect(b.calls.where((c) => c.startsWith('searchMusic:')), hasLength(1));
  });
}
