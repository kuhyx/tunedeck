/// The Android side of diagnostics (`DiagnosticsChannel.kt`).
library;

import 'package:flutter/services.dart';

/// What the platform contributes to diagnostics; faked in tests.
abstract interface class DiagnosticsPlatform {
  /// Build and device facts: `files_dir`, `version_name`, `version_code`,
  /// `git_sha`, `manufacturer`, `model`, `release`, `sdk_int`.
  Future<Map<String, Object?>> info();

  /// Network / power state (transports, VPN, Doze, data saver, ...).
  Future<Map<String, Object?>> snapshot();

  /// The newest [lines] lines of this process's logcat, oldest first.
  Future<List<String>> logcat(int lines);

  /// The upload credential JSON from the Keystore-backed vault.
  Future<String?> loadCredential();

  /// Stores [json] in the vault; null clears it.
  Future<void> saveCredential(String? json);
}

/// [DiagnosticsPlatform] over the `tunedeck/diagnostics` MethodChannel.
class DiagnosticsChannel implements DiagnosticsPlatform {
  /// Creates the client; [channel] is injectable for tests.
  const new({this.channel = const MethodChannel(name)});

  /// The platform channel name shared with `MainActivity.kt`.
  static const String name = 'tunedeck/diagnostics';

  /// The underlying platform channel.
  final MethodChannel channel;

  Future<Map<String, Object?>> _map(String method) async =>
      (await channel.invokeMapMethod<String, Object?>(method)) ?? const {};

  @override
  Future<Map<String, Object?>> info() => _map('info');

  @override
  Future<Map<String, Object?>> snapshot() => _map('snapshot');

  @override
  Future<List<String>> logcat(int lines) async =>
      (await channel.invokeListMethod<String>('logcat', lines)) ?? const [];

  @override
  Future<String?> loadCredential() =>
      channel.invokeMethod<String>('credentialLoad');

  @override
  Future<void> saveCredential(String? json) =>
      channel.invokeMethod<void>('credentialSave', json);
}
