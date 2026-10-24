import 'package:tunedeck/diagnostics/app_diagnostics.dart';
import 'package:tunedeck/host/channel_cookie_reader.dart';
import 'package:tunedeck/host/channel_latency.dart';
import 'package:tunedeck/host/host.dart';
import 'package:tunedeck/host/method_channel_transport.dart';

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
Future<AppDiagnostics> _diagnostics() async =>
    (await AppDiagnostics.open())..startBackground(); // coverage:ignore-line
