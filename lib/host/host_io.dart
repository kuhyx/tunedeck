import 'dart:async';
import 'dart:io';

import 'package:tunedeck/diagnostics/app_diagnostics.dart';
import 'package:tunedeck/diagnostics/network_blocked_watch.dart';
import 'package:tunedeck/host/channel_cookie_reader.dart';
import 'package:tunedeck/host/channel_latency.dart';
import 'package:tunedeck/host/front_end_http.dart';
import 'package:tunedeck/host/host.dart';
import 'package:tunedeck/host/method_channel_transport.dart';

/// Lets cover images load where the home DNS sinkholes their hosts.
void prepareNetwork() => HttpOverrides.global = FrontEndHttpOverrides();

/// Android: the Chaquopy core over the MethodChannel; files play from their
/// app-private path; cookies come from CookieManager; diagnostics keep a
/// log file and upload error reports.
Host createHost() => Host(
  transport: const MethodChannelTransport(),
  localUrlFor: (track) => Uri.file(track.path),
  cookieReader: const ChannelCookieReader(),
  latency: const ChannelLatency().log,
  diagnostics: _diagnostics,
);

// coverage:ignore-line -- needs the tunedeck/diagnostics platform channel
Future<AppDiagnostics> _diagnostics() async {
  // Android's blocked flag, which errorText and reports read synchronously.
  unawaited(watchNetworkBlocked()); // coverage:ignore-line
  final d = await AppDiagnostics.open(); // coverage:ignore-line
  return d..startBackground(); // coverage:ignore-line
}
