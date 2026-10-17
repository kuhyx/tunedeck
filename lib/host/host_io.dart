import 'package:tunedeck/host/channel_cookie_reader.dart';
import 'package:tunedeck/host/channel_latency.dart';
import 'package:tunedeck/host/host.dart';
import 'package:tunedeck/host/method_channel_transport.dart';

/// Android: the Chaquopy core over the MethodChannel; files play from their
/// app-private path; cookies come from CookieManager.
Host createHost() => Host(
  transport: const MethodChannelTransport(),
  localUrlFor: (track) => Uri.file(track.path),
  cookieReader: const ChannelCookieReader(),
  latency: const ChannelLatency().log,
);
