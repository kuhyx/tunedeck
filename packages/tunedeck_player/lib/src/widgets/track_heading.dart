/// Title and artist line of the now-playing panel; the artist line can link.
library;

import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/widgets/ai_dub_badge.dart';

/// Opens the artist / channel page of [track] above [context].
typedef OpenArtist = void Function(BuildContext context, Track track);

/// Big title plus the artists; tapping the artists calls [onArtist].
class TrackHeading extends StatelessWidget {
  /// Creates the heading.
  const new({
    required this.title,
    required this.artists,
    this.onArtist,
    this.aiDub = false,
    super.key,
  });

  /// Track title.
  final String title;

  /// Artist names.
  final List<String> artists;

  /// Opens the artist; `null` leaves the line plain text.
  final VoidCallback? onArtist;

  /// Leads the title with an "AI dub" badge.
  final bool aiDub;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final names = artists.join(', ');
    // Spoken-only (textgate): screen readers hear it, nothing paints it.
    final artistSemanticLabel = 'Go to artist $names';
    final line = Text(
      names,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: onArtist == null
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.primary,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (aiDub) const AiDubBadge(),
            Flexible(child: Text(title, style: theme.textTheme.titleLarge)),
          ],
        ),
        if (onArtist case final open?)
          Semantics(
            button: true,
            label: artistSemanticLabel,
            excludeSemantics: true,
            // one-look: the artist line itself is the link to the artist
            child: InkWell(
              key: const ValueKey('now-playing-artist'),
              onTap: open,
              child: line,
            ),
          )
        else
          line,
      ],
    );
  }
}
