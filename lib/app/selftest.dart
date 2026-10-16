import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// DEBUG BUILDS ONLY: lets `scripts/check_android_e2e.sh` drive the real
/// [PlayerController] over adb (debug `SelfTestReceiver` -> this channel).
///
/// Playback lives in Dart, so the host self-test cannot reach it; blind adb
/// taps cannot see the Flutter tree. Every command goes through the same
/// controller, handler and audio_service the UI uses, and answers with the
/// player state as JSON.
class SelfTestChannel {
  /// Binds the controller and backend the app runs with.
  new(
    this.player,
    this.backend, {
    required this.navigatorKey,
    this.cookieReader,
    this.loginWebView = googleWebView,
    this.channel = const MethodChannel(name),
  });

  /// Builds the login WebView (tests swap in a fake).
  final LoginWebViewBuilder loginWebView;

  /// Channel name shared with the debug `SelfTestReceiver.kt`.
  static const String name = 'tunedeck/selftest';

  /// The app's player.
  final PlayerController player;

  /// The app's backend (to look up episodes).
  final Backend backend;

  /// The app's root navigator (to open the login screen).
  final GlobalKey<NavigatorState> navigatorKey;

  /// The app's cookie reader; `open_login` needs it.
  final CookieReader? cookieReader;

  /// The underlying platform channel.
  final MethodChannel channel;

  /// Starts answering commands.
  void attach() => channel.setMethodCallHandler(handle);

  /// One command: `play_youtube {video_id}`, `play_episode {feed_url}`,
  /// `open_login`, `close_route`, `pause`, `state`. Returns the state JSON, or
  /// `{"error": ...}`.
  Future<String> handle(MethodCall call) async {
    final args = (call.arguments as Map<Object?, Object?>?) ?? const {};
    try {
      switch (call.method) {
        case 'play_youtube':
          final id = args['video_id']! as String;
          await player.playItems([YoutubeItem(Track(videoId: id, title: id))]);
        case 'play_episode':
          final feed = args['feed_url']! as String;
          final episodes = await backend.rssEpisodes(feed);
          await player.playItems([EpisodeItem(episodes.first)]);
        case 'open_login':
          navigatorKey.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => LoginScreen(
                backend: backend,
                cookieReader: cookieReader!,
                webViewBuilder: loginWebView,
              ),
            ),
          );
        case 'close_route':
          await navigatorKey.currentState!.maybePop();
        case 'pause':
          if (player.playing) await player.togglePlay();
        case 'state':
          break;
        default:
          return jsonEncode({'error': 'unknown command ${call.method}'});
      }
    } on Object catch (e) {
      return jsonEncode({'error': '$e'});
    }
    return jsonEncode(state());
  }

  /// What the check asserts on: playing, playhead and the current item.
  Map<String, Object?> state() => {
    'playing': player.playing,
    'position_ms': player.handler.playbackState.value.position.inMilliseconds,
    'processing': player.handler.playbackState.value.processingState.name,
    'title': player.current?.title,
  };
}
