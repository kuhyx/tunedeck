import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/cover_tile.dart';

/// Artwork and title; tap opens, long-press shows the author.
class FeedTile extends StatelessWidget {
  /// Creates the tile.
  const new({
    required this.feed,
    required this.labelHeight,
    required this.onOpen,
    super.key,
  });

  /// The feed.
  final Feed feed;

  /// From [coverLabelHeight].
  final double labelHeight;

  /// Opens the feed's episodes.
  final VoidCallback onOpen;

  Future<void> _details(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    builder: (sheet) => SafeArea(
      child: ListTile(
        title: Text(feed.title),
        subtitle: feed.author == null ? null : Text(feed.author!),
        trailing: const Icon(Icons.chevron_right, semanticLabel: 'Open'),
        onTap: () {
          Navigator.of(sheet).pop();
          onOpen();
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final art = feed.artwork;
    final fallback = iconCover(context, Icons.podcasts);
    return CoverTile(
      cover: art == null
          ? fallback
          : Image.network(
              coverRoute(art),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
      title: feed.title,
      labelHeight: labelHeight,
      onTap: onOpen,
      onLongPress: () => _details(context),
    );
  }
}
