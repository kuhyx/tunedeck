import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/shell.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

/// Three sections of 20 tracks: `A 1`..`A 20`, `B 1`.., and `L` (long titles).
class _HomeBackend extends FakeBackend {
  /// Registers every track in the catalogue so the fake player can resolve it.
  new() {
    tracks.addAll([..._a, ..._b, ..._l]);
  }

  static List<Track> _section(String p) => [
    for (var i = 1; i <= 20; i++) Track(videoId: '$p-$i', title: '$p $i'),
  ];

  final _a = _section('A');
  final _b = _section('B');
  // The test font (Ahem) is one em wide per letter, ~7 per line on a tile.
  // Odd: wraps onto exactly two lines. Even: needs more than two.
  final _l = [
    for (var i = 1; i <= 20; i++)
      Track(
        videoId: 'L-$i',
        title: i.isOdd ? 'Abcdef Ghijk' : 'Abcdef Ghijk Lmnopq Rstuv',
      ),
  ];

  @override
  Future<List<Section>> home() async => [
    Section(title: 'Mix A', items: _a),
    Section(title: 'Mix B', items: _b),
    Section(title: 'Mix L', items: _l),
  ];
}

void main() {
  late _HomeBackend backend;
  late PlayerController player;

  /// Pixel 6a: 1080x2400 px at 2.625 -> 411x914 dp, real insets in px.
  Future<void> pumpHome(WidgetTester tester, {double height = 2400}) async {
    tester.view.physicalSize = Size(1080, height);
    tester.view.devicePixelRatio = 2.625;
    const insets = FakeViewPadding(top: 132, bottom: 63);
    tester.view.padding = insets;
    tester.view.viewPadding = insets;
    addTearDown(tester.view.reset);
    backend = _HomeBackend();
    player = fakePlayer(backend);
    final downloads = DownloadsController(backend);
    addTearDown(() async {
      downloads.dispose();
      player.dispose();
      await player.handler.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          backend: backend,
          player: player,
          downloads: downloads,
          youtubeAvailable: true,
          cookieReader: FakeCookieReader(),
          loginWebView: fakeLoginWebView,
        ),
      ),
    );
    await player.playItems([YoutubeItem(backend.tracks[1])]);
    await tester.pumpAndSettle();
  }

  /// Titles `<prefix> n` whose centre is on screen above the mini player
  /// and takes a tap (a gesture handler is under the finger).
  List<Finder> visibleTiles(WidgetTester tester, String prefix) {
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final miniTop = tester.getTopLeft(find.byType(MiniPlayer)).dy;
    final all = find.textContaining(RegExp('^$prefix \\d+\$'));
    return [
      for (final e in all.evaluate())
        if (Offset.zero & screen case final bounds
            when bounds.contains(tester.getCenter(find.byWidget(e.widget))) &&
                tester.getRect(find.byWidget(e.widget)).bottom <= miniTop &&
                tester
                    .hitTestOnBinding(tester.getCenter(find.byWidget(e.widget)))
                    .path
                    .any((h) => h.target is RenderSemanticsGestureHandler))
          find.byWidget(e.widget),
    ];
  }

  bool shown(WidgetTester tester, String title) => visibleTiles(
    tester,
    title.split(' ').first,
  ).any((f) => tester.widget<Text>(f).data == title);

  testWidgets('home fits one screen: no vertical scroll, 9+ tiles clear of '
      'the mini player and nav bar', (tester) async {
    await pumpHome(tester);
    final scrollables = find.descendant(
      of: find.byType(HomeScreen),
      matching: find.byType(Scrollable),
    );
    final vertical = [
      for (final e in scrollables.evaluate())
        if ((e as StatefulElement).state case final ScrollableState s
            when axisDirectionToAxis(s.widget.axisDirection) == Axis.vertical)
          s,
    ];
    expect(vertical, isNotEmpty, reason: 'pull to refresh needs one');
    for (final s in vertical) {
      expect(s.position.maxScrollExtent, 0);
    }
    final tiles = visibleTiles(tester, 'A');
    expect(tiles.length, greaterThanOrEqualTo(9));
    final miniTop = tester.getTopLeft(find.byType(MiniPlayer)).dy;
    final navTop = tester.getTopLeft(find.byType(NavigationBar)).dy;
    expect(miniTop, lessThanOrEqualTo(navTop));
    for (final t in tiles) {
      expect(tester.getRect(t).bottom, lessThanOrEqualTo(miniTop));
    }
  });

  // Leftover height is the remainder of the row pitch, so try several screens.
  for (final h in <double>[2400, 2300, 2200, 2100, 2000]) {
    testWidgets('tiles fill the height at $h px: <24 dp gap above the dots, '
        '16 px titles', (tester) async {
      await pumpHome(tester, height: h);
      final tiles = visibleTiles(tester, 'A');
      final bottoms = [
        for (var n = 1; n <= tiles.length; n++)
          tester.getRect(find.byKey(ValueKey('Mix A/A-$n/${n - 1}'))).bottom,
      ];
      final dotTop = tester
          .getTopLeft(find.byKey(const ValueKey('fit-grid-dot-0')))
          .dy;
      expect(dotTop - bottoms.reduce(math.max), lessThan(24));
      final title = tester.widget<Text>(find.text('A 1'));
      expect(title.style?.fontSize, greaterThanOrEqualTo(16));
      expect(title.maxLines, 2);
    });
  }

  for (final h in <double>[2400, 2300, 2200, 2100, 2000]) {
    testWidgets('two-line titles are not clipped at $h px', (tester) async {
      await pumpHome(tester, height: h);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Mix L'));
      await tester.pumpAndSettle();
      final dotTop = tester
          .getTopLeft(find.byKey(const ValueKey('fit-grid-dot-0')))
          .dy;
      var checked = 0;
      for (var n = 1; n <= 20; n++) {
        final tile = find.byKey(ValueKey('Mix L/L-$n/${n - 1}'));
        if (tile.evaluate().isEmpty) continue;
        final label = n.isOdd ? 'Abcdef Ghijk' : 'Abcdef Ghijk Lmnopq Rstuv';
        final text = find.descendant(of: tile, matching: find.text(label));
        final para = tester.renderObject<RenderParagraph>(text);
        final style = tester.widget<Text>(text).style!;
        final lineH = style.fontSize! * (style.height ?? 1);
        final rect = tester.getRect(text);
        final box = tester.getRect(tile);
        expect(rect.height, greaterThanOrEqualTo(2 * lineH - 1), reason: label);
        final painter = TextPainter(
          text: TextSpan(text: label, style: style),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: box.width);
        expect(
          painter.computeLineMetrics().length,
          n.isEven ? greaterThan(2) : 2,
          reason: label,
        );
        expect(para.didExceedMaxLines, n.isEven, reason: label);
        expect(rect.bottom, lessThanOrEqualTo(box.bottom + 0.5), reason: label);
        expect(rect.bottom, lessThanOrEqualTo(dotTop), reason: label);
        checked++;
      }
      expect(checked, greaterThanOrEqualTo(h == 2400 ? 9 : 6));
    });
  }

  testWidgets('tapping the 3rd tile plays the whole section from index 2', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('A 3'));
    await tester.pumpAndSettle();
    expect(player.entries, hasLength(20));
    expect(player.current?.sponsorVideoId, 'A-3');
  });

  testWidgets('a second chip shows that section', (tester) async {
    await pumpHome(tester);
    expect(find.text('B 1'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Mix B'));
    await tester.pumpAndSettle();
    expect(find.text('B 1'), findsOneWidget);
    expect(find.text('A 1'), findsNothing);
  });

  testWidgets('swiping left shows the next page of the section', (
    tester,
  ) async {
    await pumpHome(tester);
    final perPage = visibleTiles(tester, 'A').length;
    expect(perPage, lessThan(20), reason: 'needs a second page');
    expect(shown(tester, 'A ${perPage + 1}'), isFalse);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(shown(tester, 'A ${perPage + 1}'), isTrue);
    expect(shown(tester, 'A 1'), isFalse);
  });
}
