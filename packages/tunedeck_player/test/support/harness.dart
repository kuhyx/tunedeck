import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import 'fake_engine.dart';
import 'scripted_backend.dart';

/// A controller over a [FakeEngine] + [ScriptedBackend].
class Rig {
  /// Builds the rig.
  Rig({bool youtube = true, SponsorPrefs? prefs})
    : backend = ScriptedBackend(),
      engine = FakeEngine() {
    controller = PlayerController(
      TunedeckAudioHandler(
        backend,
        engine,
        localUrlFor: (t) => Uri.file(t.path),
      ),
      backend,
      youtubeAvailable: youtube,
      sponsorPrefs: prefs ?? () => AppSettings.defaults,
    );
  }

  /// Backend.
  final ScriptedBackend backend;

  /// Engine.
  final FakeEngine engine;

  /// Controller under test.
  late final PlayerController controller;

  /// Queues every fake track.
  Future<void> playAll(WidgetTester tester) async {
    await controller.playItems([
      for (final t in backend.tracks) YoutubeItem(t),
    ]);
    await tester.pump();
  }

  /// Tears down.
  Future<void> dispose() async {
    controller.dispose();
    await controller.handler.dispose();
  }
}

/// Wraps [child] in the shared dark theme.
Widget app(Widget child) => MaterialApp(
  theme: buildDarkTheme(),
  home: Scaffold(body: child),
);

/// Sets the test window to [size] logical pixels.
void setSize(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
