import 'dart:typed_data';

import 'package:tunedeck/site/library.dart';

/// [SiteStorage] in memory.
class MemoryStorage implements SiteStorage {
  String? state;
  final Map<String, Uint8List> files = {};

  @override
  String? readState() => state;

  @override
  void writeState(String state) => this.state = state;

  @override
  Future<void> putFile(String key, Uint8List bytes) async => files[key] = bytes;

  @override
  Future<void> deleteFiles(Iterable<String> keys) async =>
      keys.forEach(files.remove);

  @override
  String? urlOf(String key) => files.containsKey(key) ? 'blob:$key' : null;

  @override
  int? sizeOf(String key) => files[key]?.length;
}
