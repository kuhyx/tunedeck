import 'dart:convert';

import 'package:flutter/services.dart';

/// Thin Dart end of the `tunedeck/core` MethodChannel (see DOCS-api.md).
///
/// The Kotlin side exposes exactly one method, `call(method, paramsJson)`,
/// and forwards it to the Python host; every API method rides on it so the
/// channel never needs to change when the API grows.
class CoreChannel {
  /// Creates a channel wrapper; [channel] is injectable for tests.
  const new({this.channel = const MethodChannel(name)});

  /// The platform channel name shared with `MainActivity.kt`.
  static const String name = 'tunedeck/core';

  /// The underlying platform channel.
  final MethodChannel channel;

  /// Calls API [method] with [params] and returns the decoded JSON object.
  ///
  /// Throws [CoreError] when the host answers with an `error` envelope.
  Future<Map<String, Object?>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final raw = await channel.invokeMethod<String>('call', <String, String>{
      'method': method,
      'params': jsonEncode(params),
    });
    final decoded = jsonDecode(raw ?? '{}') as Map<String, Object?>;
    final error = decoded['error'];
    if (error is Map<String, Object?>) {
      throw CoreError(
        error['code']! as String,
        error['message'] as String? ?? '',
      );
    }
    return decoded;
  }
}

/// An `{"error": {code, message}}` envelope returned by the core.
class CoreError implements Exception {
  /// Creates an error with the API [code] and a human-readable [message].
  const new(this.code, this.message);

  /// One of the codes listed in DOCS-api.md, e.g. `extract_failed`.
  final String code;

  /// Free-form detail from the core.
  final String message;

  @override
  String toString() => 'CoreError($code): $message';
}
