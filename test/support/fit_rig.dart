import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/shell.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'rig.dart';

/// The real shell on a Pixel 6a with a track playing (so the mini player is
/// up), switched to one tab.
class FitRig {
  new _(this.tester, this.player);

  /// Pixel 6a: 1080x2400 px at 2.625 -> 411x914 dp, real insets in px.
  static Future<FitRig> pump(
    WidgetTester tester,
    FakeBackend backend,
    String tab, {
    DownloadsController? downloads,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    const insets = FakeViewPadding(top: 132, bottom: 63);
    tester.view.padding = insets;
    tester.view.viewPadding = insets;
    addTearDown(tester.view.reset);
    final player = fakePlayer(backend);
    final jobs = downloads ?? DownloadsController(backend);
    addTearDown(() async {
      jobs.dispose();
      player.dispose();
      await player.handler.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          backend: backend,
          player: player,
          downloads: jobs,
          youtubeAvailable: true,
          cookieReader: FakeCookieReader(),
          loginWebView: fakeLoginWebView,
        ),
      ),
    );
    await player.playItems([YoutubeItem(backend.tracks.first)]);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)),
    );
    await tester.pumpAndSettle();
    return FitRig._(tester, player);
  }

  /// The test driving the rig.
  final WidgetTester tester;

  /// The shell's player.
  final PlayerController player;

  /// Top of the bottom chrome (mini player, then nav bar).
  double get chromeTop => tester.getTopLeft(find.byType(MiniPlayer)).dy;

  /// Every vertical scrollable under [screen].
  List<ScrollableState> verticalScrollables(Finder screen) => [
    for (final e
        in find
            .descendant(of: screen, matching: find.byType(Scrollable))
            .evaluate())
      if ((e as StatefulElement).state case final ScrollableState s
          when axisDirectionToAxis(s.widget.axisDirection) == Axis.vertical)
        s,
  ];

  /// Tiles of type [tile] whose title matches [title], fully above the
  /// bottom chrome, whose centre takes a tap on the tile itself (nothing
  /// drawn over it).
  List<Finder> clearTiles(Type tile, RegExp title) {
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final found = <Finder>[];
    for (final e in find.byType(tile).evaluate()) {
      final f = find.byWidget(e.widget);
      // A word-free tile (textgate) carries its name only as a spoken label.
      final spoken = find.descendant(of: f, matching: find.byType(Semantics));
      final texts = find.descendant(of: f, matching: find.byType(Text));
      final named =
          spoken.evaluate().any(
            (s) =>
                title.hasMatch((s.widget as Semantics).properties.label ?? '-'),
          ) ||
          texts.evaluate().any(
            (t) => title.hasMatch((t.widget as Text).data ?? ''),
          );
      if (!named) continue;
      final rect = tester.getRect(f);
      if (!(Offset.zero & screen).contains(rect.center)) continue;
      if (rect.top < 0 || rect.bottom > chromeTop) continue;
      if (!_hitsOwn(e, rect.center)) continue;
      found.add(f);
    }
    return found;
  }

  bool _hitsOwn(Element tile, Offset at) {
    final own = <RenderObject>{};
    void visit(Element e) {
      if (e is RenderObjectElement) own.add(e.renderObject);
      e.visitChildren(visit);
    }

    visit(tile);
    final path = tester.hitTestOnBinding(at).path;
    return path.isNotEmpty &&
        own.contains(path.first.target) &&
        path.any((h) => h.target is RenderSemanticsGestureHandler);
  }

  /// Drags the first of [tiles] up and down; it must not move.
  Future<void> expectNoVerticalScroll(List<Finder> tiles) async {
    final before = tester.getRect(tiles.first);
    await tester.drag(tiles[tiles.length ~/ 2], const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getRect(tiles.first), before);
  }
}
