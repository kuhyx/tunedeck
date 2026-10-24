/// Keeps [NetworkBlockedState] in step with Android (`DiagnosticsChannel.kt`).
library;

import 'package:flutter/services.dart';
import 'package:tunedeck/diagnostics/diagnostics_channel.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Kotlin pushes `networkBlockedChanged(bool?)` from its default-network
/// callback; this installs the handler first and only then pulls the
/// current value (`networkBlocked`), so the first callback (which may fire
/// before Dart is listening) is never lost. A push that lands while the
/// pull is in flight is newer and wins. Never throws: on failure the flag
/// stays unknown.
Future<void> watchNetworkBlocked({
  MethodChannel channel = const MethodChannel(DiagnosticsChannel.name),
}) async {
  var pushes = 0;
  channel.setMethodCallHandler((call) async {
    if (call.method != 'networkBlockedChanged') return;
    pushes++;
    NetworkBlockedState.blocked = call.arguments as bool?;
  });
  final before = pushes;
  try {
    final now = await channel.invokeMethod<bool>('networkBlocked');
    if (pushes == before) NetworkBlockedState.blocked = now;
  } on Exception {
    // PlatformException / MissingPluginException: unknown, as before.
  }
}
