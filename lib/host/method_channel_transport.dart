import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// [Transport] over the `tunedeck/core` MethodChannel (Android).
///
/// Kotlin exposes exactly one method, `call(method, paramsJson) -> json`, and
/// runs the Python core on a worker thread, so a seconds-long extraction
/// never blocks the main looper. The `{"error": ...}` envelope is returned,
/// not thrown: [JsonBackend] maps it to a `BackendException`. Channel-level
/// failures become an `internal` envelope so callers see one error shape.
class MethodChannelTransport implements Transport {
  /// Creates the transport; [channel] is injectable for tests.
  const new({this.channel = const MethodChannel(name)});

  /// The platform channel name shared with `MainActivity.kt`.
  static const String name = 'tunedeck/core';

  /// The underlying platform channel.
  final MethodChannel channel;

  @override
  Future<Json> call(String method, Json params) async {
    try {
      final raw = await channel.invokeMethod<String>('call', <String, String>{
        'method': method,
        'params': jsonEncode(params),
      });
      final decoded = jsonDecode(raw ?? '{}');
      if (decoded is Json) return decoded;
      return _internal('core answered ${decoded.runtimeType}, not an object');
    } on PlatformException catch (e) {
      return _internal('${e.code}: ${e.message}');
    } on MissingPluginException catch (e) {
      return _internal('${e.message}');
    } on FormatException catch (e) {
      return _internal('core answered invalid JSON: ${e.message}');
    }
  }

  static Json _internal(String message) => {
    'error': {'code': 'internal', 'message': message},
  };
}
