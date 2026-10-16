import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/main.dart' as app;

void main() {
  // main() starts audio_service, which needs the platform; the pieces it
  // wires (createHost, bootstrap, TunedeckApp) are tested on their own.
  test('entry point is exported', () => expect(app.main, isA<Function>()));
}
