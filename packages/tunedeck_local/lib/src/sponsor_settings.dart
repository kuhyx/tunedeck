/// Settings tiles: the SponsorBlock section and "Download everything I play".
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/settings_controller.dart';

Future<void> _save(BuildContext context, Future<void> Function() change) async {
  try {
    await change();
  } on Object catch (e, s) {
    reportBreak(e, s, where: 'settings: sponsorblock');
    if (context.mounted) {
      showError(context, 'Could not save setting: ${errorText(e)}');
    }
  }
}

/// What happens to a segment of [c]: a mark, its word, and the long form
/// for a screen reader.
Widget _what(SponsorCategory c) {
  final does = switch (c) {
    SponsorCategory.exclusiveAccess || SponsorCategory.chapter => (
      icon: Icons.label_outline,
      word: 'Label',
      spoken: 'Label only',
    ),
    SponsorCategory.poiHighlight => (
      icon: Icons.flag_outlined,
      word: 'Jump',
      spoken: '"Jump to highlight" on Now playing',
    ),
    _ => (
      icon: Icons.skip_next,
      word: 'Skip',
      spoken: 'Skipped automatically (or muted)',
    ),
  };
  return Tooltip(
    message: does.word,
    child: Icon(does.icon, semanticLabel: does.spoken),
  );
}

/// Master switch plus one switch per category (all on by default).
class SponsorBlockSettings extends StatelessWidget {
  /// Creates the section.
  const new({required this.settings, super.key});

  /// The app settings.
  final SettingsController settings;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) {
      final s = settings.value;
      return Column(
        children: [
          // Icon-only master switch (textgate): the scissors cut sponsored
          // segments out of YouTube Music and YouTube playback.
          CheckboxListTile(
            secondary: const Tooltip(
              message: 'SponsorBlock',
              child: Icon(
                Icons.content_cut,
                semanticLabel: 'Skip sponsored segments, via SponsorBlock',
              ),
            ),
            value: s.sponsorblock,
            onChanged: (on) => unawaited(
              _save(context, () => settings.update(sponsorblock: on)),
            ),
          ),
          for (final c in SponsorCategory.values)
            CheckboxListTile(
              secondary: _what(c),
              title: Text(c.label),
              value: s.categories[c] ?? true,
              onChanged: s.sponsorblock
                  ? (on) => unawaited(
                      _save(
                        context,
                        () => settings.update(categories: {c: on!}),
                      ),
                    )
                  : null,
            ),
        ],
      );
    },
  );
}

/// "Download everything I play" (on by default), top of the Downloads tab.
class AutoDownloadTile extends StatelessWidget {
  /// Creates the tile.
  const new({required this.settings, super.key});

  /// The app settings.
  final SettingsController settings;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => CheckboxListTile(
      // Icon-only (textgate): on means every play is also downloaded.
      secondary: const Tooltip(
        message: 'Auto-download',
        child: Icon(
          Icons.download_for_offline_outlined,
          semanticLabel: 'Download everything I play',
        ),
      ),
      value: settings.value.autoDownload,
      onChanged: (on) =>
          unawaited(_save(context, () => settings.update(autoDownload: on))),
    ),
  );
}
