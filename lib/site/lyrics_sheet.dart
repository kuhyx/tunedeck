/// Lyrics of the playing file, following the playhead when timed.
library;

import 'dart:async';
import 'dart:convert';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck/site/lrc.dart';
import 'package:tunedeck/site/site_ui.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// Opens the lyrics sheet.
class LyricsButton extends StatelessWidget {
  /// Creates the button.
  const new({required this.app, super.key});

  /// The app's services.
  final SiteApp app;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Lyrics',
    icon: const Icon(Icons.lyrics_outlined, semanticLabel: 'Lyrics'),
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LyricsSheet(app: app),
    ),
  );
}

class _LyricsSheet extends StatefulWidget {
  const new({required this.app});

  final SiteApp app;

  @override
  State<_LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends State<_LyricsSheet> {
  Future<void> _open(String path) async {
    final picked = await widget.app.pickFiles(folder: false);
    if (picked.isEmpty) return;
    final text = utf8.decode(await picked.first.read(), allowMalformed: true);
    if (!mounted) return;
    setState(() => widget.app.library.setLyrics(path, text));
  }

  Widget _lines(String text, Duration position) {
    final lines = parseLyrics(text);
    final now = currentLine(lines, position);
    final theme = Theme.of(context);
    return ListView(
      children: [
        for (final (i, line) in lines.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Text(
              line.text,
              textAlign: TextAlign.center,
              style: i == now
                  ? theme.textTheme.titleLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    )
                  : theme.textTheme.bodyLarge,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.app.player;
    return FractionallySizedBox(
      heightFactor: 0.7,
      child: ListenableBuilder(
        listenable: Listenable.merge([player, player.position]),
        builder: (context, _) {
          final item = player.current;
          if (item is! LocalItem) return const SizedBox.shrink();
          final text = widget.app.library.lyricsOf(item.track.path);
          return Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    tooltip: 'Open lyrics file',
                    icon: const Icon(
                      Icons.upload_file,
                      semanticLabel: 'Open lyrics file',
                    ),
                    onPressed: () => unawaited(_open(item.track.path)),
                  ),
                ),
                Expanded(
                  child: text == null
                      ? const Icon(
                          Icons.lyrics_outlined,
                          semanticLabel: 'No lyrics for this file',
                        )
                      : _lines(text, player.position.value),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
