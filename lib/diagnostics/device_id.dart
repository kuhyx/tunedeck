/// The per-install device id that names every upload.
library;

import 'dart:io';
import 'dart:math' show Random;

final RegExp _valid = RegExp(r'^[0-9a-f]{32}$');

/// `<root>/device_id`: 32 random hex chars, generated on first use and
/// kept for the life of the install (never a fixed `phone` constant).
Future<String> loadDeviceId(Directory root) async {
  final f = File('${root.path}/device_id');
  if (f.existsSync()) {
    final id = (await f.readAsString()).trim();
    if (_valid.hasMatch(id)) return id;
  }
  final rnd = Random.secure();
  final id = [for (var i = 0; i < 16; i++) rnd.nextInt(256).toRadixString(16)]
      .map((h) => h.padLeft(2, '0'))
      .join();
  await root.create(recursive: true);
  await f.writeAsString(id);
  return id;
}
