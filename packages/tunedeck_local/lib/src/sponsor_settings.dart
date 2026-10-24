/// Settings tiles: the SponsorBlock section and "Download everything I play".
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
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

String _what(SponsorCategory c) => switch (c) {
  SponsorCategory.exclusiveAccess || SponsorCategory.chapter => 'Label only',
  SponsorCategory.poiHighlight => '"Jump to highlight" on Now playing',
  _ => 'Skipped automatically (or muted)',
};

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
          const SectionHeader('SponsorBlock'),
          SwitchListTile(
            secondary: const Icon(Icons.fast_forward_outlined),
            title: const Text('Skip sponsored segments'),
            subtitle: const Text('YouTube Music and YouTube, via SponsorBlock'),
            value: s.sponsorblock,
            onChanged: (on) => unawaited(
              _save(context, () => settings.update(sponsorblock: on)),
            ),
          ),
          for (final c in SponsorCategory.values)
            SwitchListTile(
              title: Text(c.label),
              subtitle: Text(_what(c)),
              value: s.categories[c] ?? true,
              onChanged: s.sponsorblock
                  ? (on) => unawaited(
                      _save(
                        context,
                        () => settings.update(categories: {c: on}),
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
    builder: (context, _) => SwitchListTile(
      secondary: const Icon(Icons.download_for_offline_outlined),
      title: const Text('Download everything I play'),
      subtitle: const Text('Plays from the download next time, also offline'),
      value: settings.value.autoDownload,
      onChanged: (on) =>
          unawaited(_save(context, () => settings.update(autoDownload: on))),
    ),
  );
}
