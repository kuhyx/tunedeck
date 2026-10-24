/// "Start radio": a YouTube Music radio as an auto-extending queue.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/widgets.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// Keeps radio [playlistId] going: more tracks after the queue's [last]
/// item, by its YouTube id (also for a downloaded copy). An item with no
/// YouTube id (episode, local file) extends with nothing.
QueueExtender radioExtender(Backend backend, String playlistId) =>
    (last) async {
      final id = last.sponsorVideoId;
      if (id == null) return const [];
      final page = await backend.radio(id, playlistId: playlistId);
      return [for (final t in page.tracks) YoutubeItem(t)];
    };

/// Replaces the queue with [seed] and its radio, playing [seed]; the
/// queue's radio tag is the radio playlist id (restored on relaunch). A
/// failing first page throws its [BackendException] and keeps the queue.
Future<void> startRadio(
  PlayerController player,
  Backend backend,
  Track seed,
) async {
  final page = await backend.radio(seed.videoId);
  await player.playItems(
    [YoutubeItem(seed), for (final t in page.tracks) YoutubeItem(t)],
    extender: radioExtender(backend, page.playlistId),
    radioTag: page.playlistId,
  );
}

/// [startRadio] from a screen: a failure is an error snackbar there.
Future<void> startRadioWithFeedback(
  BuildContext context,
  PlayerController player,
  Backend backend,
  Track seed,
) async {
  try {
    await startRadio(player, backend, seed);
  } on BackendException catch (e, s) {
    reportBreak(e, s, where: 'radio');
    if (context.mounted) showError(context, errorText(e));
  }
}
