import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_player/src/session_interruptions.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

void main() {
  Interruption? map(bool begin, AudioInterruptionType type) =>
      interruptionOf(AudioInterruptionEvent(begin, type));

  test('AUDIOFOCUS_LOSS (begin, unknown) is permanent', () {
    expect(map(true, AudioInterruptionType.unknown), Interruption.permanent);
  });

  test('LOSS_TRANSIENT (begin, pause) is transient; its regain ends it', () {
    expect(map(true, AudioInterruptionType.pause), Interruption.transient);
    expect(map(false, AudioInterruptionType.pause), Interruption.ended);
  });

  test('ducking is left to the system; an unknown end changes nothing', () {
    expect(map(true, AudioInterruptionType.duck), isNull);
    expect(map(false, AudioInterruptionType.duck), isNull);
    expect(map(false, AudioInterruptionType.unknown), isNull);
  });
}
