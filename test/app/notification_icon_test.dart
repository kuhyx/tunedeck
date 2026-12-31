import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

void main() {
  test('the media notification has its own icon, not the launcher one', () {
    // audio_service finds it by name at runtime: a typo breaks the
    // notification, and a shrunk build may drop it unless keep.xml names it.
    const res = 'android/app/src/main/res';
    final icon = kTunedeckAudioConfig.androidNotificationIcon;
    expect(icon, startsWith('drawable/'));
    expect(File('$res/$icon.xml').existsSync(), isTrue);
    expect(File('$res/raw/keep.xml').readAsStringSync(), contains('@$icon'));
  });
}
