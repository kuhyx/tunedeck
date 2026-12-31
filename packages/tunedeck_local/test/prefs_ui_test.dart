import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

import 'helpers.dart';

class _NoSave extends ScriptedBackend {
  @override
  Future<AppSettings> updateSettings({
    bool? autoDownload,
    bool? sponsorblock,
    Map<SponsorCategory, bool>? categories,
    String? encoderUrl,
    String? encoderToken,
  }) async => throw netError;
}

void main() {
  Future<SettingsController> loaded(Backend b) async {
    final s = SettingsController(b);
    await s.load();
    return s;
  }

  // A switch row by its category word (content) or, for the icon-only rows,
  // by the icon's spoken label.
  Finder switchTile(String title) => find.ancestor(
    of: find.byWidgetPredicate(
      (w) =>
          (w is Text && w.data == title) ||
          (w is Icon && w.semanticLabel == title),
    ),
    matching: find.byType(CheckboxListTile),
  );

  const master = 'Skip sponsored segments, via SponsorBlock';

  bool isOn(WidgetTester t, String title) =>
      t.widget<CheckboxListTile>(switchTile(title)).value!;

  testWidgets('SponsorBlock section: master and per-category switches', (
    tester,
  ) async {
    final b = ScriptedBackend();
    final s = await loaded(b);
    await pumpScreen(
      tester,
      SettingsScreen(backend: b, settings: s, onLogin: () async {}),
    );
    expect(switchTile(master), findsOneWidget);
    for (final c in SponsorCategory.values) {
      expect(isOn(tester, c.label), isTrue, reason: c.wire);
    }
    await tester.ensureVisible(switchTile('Intro'));
    await tester.pump();
    await tester.tap(switchTile('Intro'));
    await tester.pump();
    expect((await b.settings()).categoryOn(SponsorCategory.intro), isFalse);
    expect(isOn(tester, 'Intro'), isFalse);
    await tester.ensureVisible(switchTile(master));
    await tester.pump();
    await tester.tap(switchTile(master));
    await tester.pump();
    expect((await b.settings()).sponsorblock, isFalse);
    final intro = tester.widget<CheckboxListTile>(switchTile('Outro'));
    expect(intro.onChanged, isNull); // greyed out under the master switch
  });

  testWidgets('a failed save shows an error and keeps the old value', (
    tester,
  ) async {
    final b = _NoSave();
    final s = await loaded(b);
    await pumpScreen(
      tester,
      SettingsScreen(backend: b, settings: s, onLogin: () async {}),
    );
    await tester.ensureVisible(switchTile('Sponsor'));
    await tester.pump();
    await tester.tap(switchTile('Sponsor'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(isOn(tester, 'Sponsor'), isTrue);
  });

  testWidgets('PC encoder: address + token saved, then forgotten', (
    tester,
  ) async {
    final b = ScriptedBackend();
    final s = await loaded(b);
    await pumpScreen(
      tester,
      SettingsScreen(backend: b, settings: s, onLogin: () async {}),
    );
    final tile = find.byKey(const Key('pc-encoder'));
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('pc-encoder-url')),
      '192.168.1.43:8779',
    );
    await tester.enterText(find.byKey(const Key('pc-encoder-token')), ' tk ');
    await tester.ensureVisible(find.byKey(const Key('pc-encoder-save')));
    await tester.tap(find.byKey(const Key('pc-encoder-save')));
    await tester.pumpAndSettle();
    final saved = await b.settings();
    expect(saved.encoderUrl, 'http://192.168.1.43:8779');
    expect(saved.encoderToken, 'tk');
    expect(find.text('http://192.168.1.43:8779'), findsWidgets);
    await tester.tap(find.byKey(const Key('pc-encoder-clear')));
    await tester.pumpAndSettle();
    expect((await b.settings()).encoderUrl, isEmpty);
  });

  testWidgets('no SponsorBlock section without YouTube', (tester) async {
    final b = ScriptedBackend(youtubeAvailable: false);
    final s = await loaded(b);
    await pumpScreen(
      tester,
      SettingsScreen(backend: b, settings: s, onLogin: () async {}),
    );
    expect(switchTile(master), findsNothing);
  });

  testWidgets('Downloads: "Download everything I play" switch on top', (
    tester,
  ) async {
    final b = ScriptedBackend();
    final s = await loaded(b);
    final c = DownloadsController(b);
    addTearDown(c.dispose);
    await pumpScreen(
      tester,
      DownloadsScreen(
        backend: b,
        downloads: c,
        settings: s,
        onPlayLocal: (_, _) {},
      ),
    );
    expect(isOn(tester, 'Download everything I play'), isTrue);
    expect(find.byType(EmptyIcon), findsOneWidget);
    await tester.tap(switchTile('Download everything I play'));
    await tester.pump();
    expect((await b.settings()).autoDownload, isFalse);
    expect(isOn(tester, 'Download everything I play'), isFalse);
  });

  testWidgets('Downloads: a failed save shows an error', (tester) async {
    final b = _NoSave();
    final s = await loaded(b);
    final c = DownloadsController(b);
    addTearDown(c.dispose);
    await pumpScreen(
      tester,
      DownloadsScreen(
        backend: b,
        downloads: c,
        settings: s,
        onPlayLocal: (_, _) {},
      ),
    );
    await tester.tap(switchTile('Download everything I play'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Could not save'), findsOneWidget);
  });

  testWidgets('Downloads: the switch sits behind an app-bar button', (
    tester,
  ) async {
    final b = ScriptedBackend()
      ..files.add(
        const LocalTrack(
          path: '/m/a.m4a',
          title: 'A',
          source: TrackSource.youtube,
        ),
      );
    final s = await loaded(b);
    final c = DownloadsController(b);
    addTearDown(c.dispose);
    await pumpScreen(
      tester,
      DownloadsScreen(
        backend: b,
        downloads: c,
        settings: s,
        onPlayLocal: (_, _) {},
      ),
    );
    expect(switchTile('Download everything I play'), findsNothing);
    await tester.tap(find.byIcon(Icons.download_for_offline_outlined));
    await tester.pumpAndSettle();
    expect(isOn(tester, 'Download everything I play'), isTrue);
  });
}
