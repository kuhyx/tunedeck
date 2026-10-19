/// The player queue, saved in the core between launches.
library;

import 'dart:async';
import 'dart:developer' as developer;

import 'package:tunedeck/app/radio.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// [QueueStore] over the core's `queue_get` / `queue_set`.
class BackendQueueStore implements QueueStore {
  /// Stores through [backend].
  const new(this.backend);

  /// The core.
  final Backend backend;

  /// The saved snapshot; `null` when there is none, the core fails, or it
  /// no longer parses (a bad save must not break start-up).
  @override
  Future<QueueSnapshot?> load() async {
    try {
      final json = await backend.loadQueue();
      return json == null ? null : QueueSnapshot.fromJson(json);
    } on Object catch (e, st) {
      developer.log('saved queue unreadable', error: e, stackTrace: st);
      return null;
    }
  }

  @override
  Future<void> save(QueueSnapshot snapshot) =>
      backend.saveQueue(snapshot.toJson());
}

/// Puts the saved queue back, paused at its item and playhead; a saved
/// radio keeps extending where YouTube is available. The item resolves in
/// the background, so start-up does not wait for the network.
Future<void> restoreSavedQueue(
  PlayerController player,
  Backend backend,
  QueueStore store, {
  required bool youtube,
}) async {
  final snapshot = await store.load();
  if (snapshot == null || snapshot.items.isEmpty) return;
  final tag = snapshot.radioTag;
  unawaited(
    player.restore(
      snapshot,
      extender: youtube && tag != null ? radioExtender(backend, tag) : null,
    ),
  );
}
