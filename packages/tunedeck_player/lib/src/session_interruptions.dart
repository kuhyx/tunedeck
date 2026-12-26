/// audio_session's focus events, as the engine's [Interruption]s.
library;

import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:tunedeck_player/src/audio_engine.dart';

/// Maps one audio_session event. On Android `AUDIOFOCUS_LOSS` arrives as
/// (begin, unknown), `LOSS_TRANSIENT` as (begin, pause) and its regain as
/// (end, pause); `LOSS_TRANSIENT_CAN_DUCK` arrives as duck (the music
/// configuration does not pause when ducked) and is left to the system,
/// which lowers the volume itself. null = nothing to do.
Interruption? interruptionOf(AudioInterruptionEvent e) =>
    switch ((e.begin, e.type)) {
      (true, AudioInterruptionType.unknown) => Interruption.permanent,
      (true, AudioInterruptionType.pause) => Interruption.transient,
      (false, AudioInterruptionType.pause) => Interruption.ended,
      _ => null,
    };

/// Focus changes and headphone unplugs of the app's audio session.
// It needs the platform audio session. (The marker stands alone on its line: with text
// after it `flutter test --coverage` does not see it, and hangs at the end marker.)
// coverage:ignore-start
Stream<Interruption> sessionInterruptions() {
  final subs = <StreamSubscription<Object?>>[];
  late final StreamController<Interruption> out;
  out = StreamController<Interruption>.broadcast(
    onListen: () async {
      final session = await AudioSession.instance;
      subs
        ..add(
          session.interruptionEventStream.listen((e) {
            if (interruptionOf(e) case final Interruption i) out.add(i);
          }),
        )
        ..add(
          session.becomingNoisyEventStream.listen(
            (_) => out.add(Interruption.noisy),
          ),
        );
    },
    onCancel: () async {
      for (final s in subs) {
        await s.cancel();
      }
      subs.clear();
    },
  );
  return out.stream;
}

// coverage:ignore-end
