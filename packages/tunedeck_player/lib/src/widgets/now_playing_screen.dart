/// Full-screen player: artwork, title, seek bar, controls, like, queue,
/// start radio / save queue actions.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_player/src/player_controller.dart';
import 'package:tunedeck_player/src/queue_item.dart';
import 'package:tunedeck_player/src/widgets/artwork.dart';
import 'package:tunedeck_player/src/widgets/artwork_seek_gestures.dart';
import 'package:tunedeck_player/src/widgets/now_playing_actions.dart';
import 'package:tunedeck_player/src/widgets/player_controls.dart';
import 'package:tunedeck_player/src/widgets/queue_list.dart';
import 'package:tunedeck_player/src/widgets/seek_bar.dart';
import 'package:tunedeck_player/src/widgets/sponsor_row.dart';
import 'package:tunedeck_player/src/widgets/track_heading.dart';

/// Side-by-side player and queue at and above this width.
const double _wideBreakpoint = 840;

/// Artwork edge on tall / short screens.
const double _artLarge = 320;
const double _artSmall = 192;

class _PlayPauseIntent extends Intent {
  const new();
}

class _NextIntent extends Intent {
  const new();
}

class _PreviousIntent extends Intent {
  const new();
}

/// The now-playing route. Escape goes back; media keys drive playback.
class NowPlayingScreen extends StatelessWidget {
  /// Creates the screen.
  const new({
    required this.controller,
    this.onOpenArtist,
    this.onStartRadio,
    this.onSaveQueue,
    this.extraActions = const [],
    super.key,
  });

  /// The player.
  final PlayerController controller;

  /// Opens the artist / channel of the playing YouTube track (the app wires
  /// it to the library pages); `null` leaves the artist line plain.
  final OpenArtist? onOpenArtist;

  /// "Start radio" from the playing YouTube track; `null` hides it.
  final StartRadioFrom? onStartRadio;

  /// App bar actions before the screen's own.
  final List<Widget> extraActions;

  /// "Save queue as playlist"; `null` hides it.
  final SaveQueue? onSaveQueue;

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
      SingleActivator(LogicalKeyboardKey.mediaPlayPause): _PlayPauseIntent(),
      SingleActivator(LogicalKeyboardKey.mediaTrackNext): _NextIntent(),
      SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): _PreviousIntent(),
    },
    child: Actions(
      actions: {
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) => Navigator.of(context).maybePop(),
        ),
        _PlayPauseIntent: CallbackAction<_PlayPauseIntent>(
          onInvoke: (_) => controller.togglePlay(),
        ),
        _NextIntent: CallbackAction<_NextIntent>(
          onInvoke: (_) => controller.next(),
        ),
        _PreviousIntent: CallbackAction<_PreviousIntent>(
          onInvoke: (_) => controller.previous(),
        ),
      },
      child: FocusScope(
        autofocus: true,
        child: Scaffold(
          // textgate: no title; the artwork and controls say where you are.
          appBar: AppBar(
            actions: [
              ...extraActions,
              NowPlayingActions(
                controller: controller,
                onStartRadio: onStartRadio,
                onSaveQueue: onSaveQueue,
              ),
            ],
          ),
          body: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => LayoutBuilder(
              builder: (context, box) => box.maxWidth >= _wideBreakpoint
                  ? _wide(context)
                  : _narrow(context),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _queueHeader() => SliverToBoxAdapter(
    // textgate: a queue icon instead of the "Queue" heading.
    child: Padding(
      padding: SectionHeader.defaultPadding,
      child: Row(
        children: [
          const Icon(
            Icons.queue_music,
            key: ValueKey('now-playing-queue-header'),
            semanticLabel: 'Queue',
          ),
          const Spacer(),
          if (controller.radioActive) const RadioBadge(),
        ],
      ),
    ),
  );

  Widget _narrow(BuildContext context) => CustomScrollView(
    slivers: [
      SliverToBoxAdapter(
        child: _NowPlayingPanel(
          controller: controller,
          onOpenArtist: onOpenArtist,
        ),
      ),
      _queueHeader(),
      QueueSliver(controller: controller),
    ],
  );

  Widget _wide(BuildContext context) => Row(
    children: [
      Expanded(
        child: SingleChildScrollView(
          child: _NowPlayingPanel(
            controller: controller,
            onOpenArtist: onOpenArtist,
          ),
        ),
      ),
      const VerticalDivider(width: 1),
      Expanded(
        child: CustomScrollView(
          slivers: [
            _queueHeader(),
            QueueSliver(controller: controller),
          ],
        ),
      ),
    ],
  );
}

class _NowPlayingPanel extends StatelessWidget {
  const new({required this.controller, this.onOpenArtist});

  final PlayerController controller;

  final OpenArtist? onOpenArtist;

  @override
  Widget build(BuildContext context) {
    final item = controller.current;
    final short = MediaQuery.sizeOf(context).height < 700;
    final open = onOpenArtist;
    final track = item is YoutubeItem ? item.track : null;
    final linked =
        track != null &&
        (track.artistLinks.isNotEmpty || track.channelId != null);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        children: [
          ArtworkSeekGestures(
            controller: controller,
            child: Artwork(
              url: item?.artwork,
              size: short ? _artSmall : _artLarge,
              radius: AppRadius.md,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: TrackHeading(
                  title: item?.title ?? '',
                  artists: item?.artists ?? const [],
                  aiDub: item != null && controller.isAiDub(item),
                  onArtist: open != null && linked
                      ? () => open(context, track)
                      : null,
                ),
              ),
              LikeButton(controller: controller),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          SeekBar(controller: controller),
          SponsorRow(controller: controller),
          PlayerControls(controller: controller),
        ],
      ),
    );
  }
}
