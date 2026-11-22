/// One track row and the track list built from it.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/src/like_button.dart';
import 'package:tunedeck_library/src/shown_track.dart';
import 'package:tunedeck_library/src/track_actions.dart';

const double _thumbSize = 48;

/// Square thumbnail with a music-note fallback.
class TrackThumb extends StatelessWidget {
  /// Creates the thumbnail for [url] (may be null).
  const new(this.url, {super.key});

  /// Image URL, if any.
  final String? url;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: _thumbSize,
      height: _thumbSize,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Icon(Icons.music_note),
    );
    final u = url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: u == null
          ? fallback
          : Image.network(
              u,
              width: _thumbSize,
              height: _thumbSize,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

/// A track row: thumbnail, title, artists, like heart and action menu.
class TrackTile extends StatelessWidget {
  /// Creates a row; tapping it calls [onPlay].
  const new({
    required this.backend,
    required this.track,
    required this.onPlay,
    this.initiallyLiked,
    this.onRemove,
    this.onLogin,
    this.onPlayTracks,
    super.key,
  });

  /// Backend used by like / playlist / download actions.
  final Backend backend;

  /// The track shown.
  final Track track;

  /// Play this track.
  final VoidCallback onPlay;

  /// Starting like state; defaults to `track.liked`.
  final bool? initiallyLiked;

  /// Offered as "Remove from playlist" when non-null.
  final VoidCallback? onRemove;

  /// Opens login from a logged-out sub-state.
  final VoidCallback? onLogin;

  /// Playback for pages the menu opens ("Go to artist" / "Go to channel");
  /// without it the menu offers neither.
  final PlayTracks? onPlayTracks;

  @override
  Widget build(BuildContext context) =>
      ShownTrack(track: track, child: _row(context));

  /// Search rows get their numbers on a line of their own, so a long
  /// channel name on a phone cannot push views / age / length out of sight.
  bool get _twoLines => hasSearchStats(track) && trackByline(track).isNotEmpty;

  Widget _subtitle() {
    Text line(String text, {int lines = 1}) =>
        Text(text, maxLines: lines, overflow: TextOverflow.ellipsis);
    if (!_twoLines) return line(trackSubtitle(track));
    // ~30 characters fit beside the buttons on a 411 dp phone: the numbers
    // may wrap once rather than lose the age or the length.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [line(trackByline(track)), line(trackStats(track), lines: 2)],
    );
  }

  Widget _row(BuildContext context) => ListTile(
    leading: TrackThumb(track.thumbnail),
    title: Row(
      children: [
        if (track.live) const LiveBadge(),
        Flexible(
          child: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
    subtitle: _subtitle(),
    isThreeLine: _twoLines,
    onTap: onPlay,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LikeButton(
          backend: backend,
          track: track,
          initiallyLiked: initiallyLiked,
        ),
        IconButton(
          tooltip: 'More',
          icon: const Icon(Icons.more_vert, semanticLabel: 'More'),
          onPressed: () => showTrackActions(
            context,
            backend: backend,
            track: track,
            onPlay: onPlay,
            onRemove: onRemove,
            onLogin: onLogin,
            onPlayTracks: onPlayTracks,
          ),
        ),
      ],
    ),
  );
}

/// The red "LIVE" tag on a stream that is live right now.
class LiveBadge extends StatelessWidget {
  /// Creates the badge.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(right: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      decoration: BoxDecoration(
        color: scheme.error,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        'LIVE',
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: scheme.onError),
      ),
    );
  }
}

/// Scrollable list of [tracks]; tapping row `i` plays the list from `i`.
class TrackListView extends StatelessWidget {
  /// Creates the list.
  const new({
    required this.backend,
    required this.tracks,
    required this.onPlayTracks,
    this.initiallyLiked,
    this.onRemove,
    this.onLogin,
    super.key,
  });

  /// Backend for per-row actions.
  final Backend backend;

  /// Rows to show.
  final List<Track> tracks;

  /// Start playback of the list at an index.
  final PlayTracks onPlayTracks;

  /// Starting like state for every row (true on Liked songs).
  final bool? initiallyLiked;

  /// When set, rows offer "Remove from playlist" and call this.
  final void Function(Track track)? onRemove;

  /// Opens login.
  final VoidCallback? onLogin;

  @override
  Widget build(BuildContext context) => ListView.builder(
    itemCount: tracks.length,
    itemBuilder: (context, i) {
      final t = tracks[i];
      final remove = onRemove;
      // Keyed by id (+ repeat count) so a removal keeps sibling like state.
      final repeat = tracks.take(i).where((x) => x.videoId == t.videoId);
      return TrackTile(
        key: ValueKey('${t.videoId}#${repeat.length}'),
        backend: backend,
        track: t,
        initiallyLiked: initiallyLiked,
        onPlay: () => onPlayTracks(tracks, i),
        onRemove: remove == null ? null : () => remove(t),
        onLogin: onLogin,
        onPlayTracks: onPlayTracks,
      );
    },
  );
}
