import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

/// Sends latency records to Kotlin (`LatencyLog.kt`): logcat tag
/// `tunedeck.latency` plus a capped `latency.jsonl` in the app's files dir,
/// which `scripts/latency_report.sh` reads back.
class ChannelLatency {
  /// Creates the sink; [channel] is injectable for tests.
  const new({this.channel = const MethodChannel(name)});

  /// The platform channel name shared with `MainActivity.kt`.
  static const String name = 'tunedeck/latency';

  /// The underlying platform channel.
  final MethodChannel channel;

  /// Fire and forget: logging must never affect playback.
  void log(Map<String, Object?> record) {
    unawaited(_send(jsonEncode(record)));
  }

  Future<void> _send(String line) async {
    try {
      await channel.invokeMethod<void>('log', line);
    } on Object {
      // No Kotlin side (tests, other hosts): the record is simply dropped.
    }
  }
}
