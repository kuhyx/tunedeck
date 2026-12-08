import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck/app/radio.dart';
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

  /// Automatic SponsorBlock skips seen since [attach].
  int skips = 0;

  /// The player errors shown since [attach] (`state.errors`), oldest first.
  final List<String> errors = [];

  /// Starts answering commands.
  void attach() {
    player.sponsor.skips.listen((_) => skips++);
    player.errors.listen((e) => errors.add('${e.error}'));
    channel.setMethodCallHandler(handle);
  }

  /// One command: `play_youtube {video_id | video_ids, track_json?}`,
  /// `next`, `shown {video_id}` (a row came into view: prefetch),
  /// `play_episode {feed_url}`, `open_login`, `open_artist {artist_id}`,
  /// `open_channel {channel_id}` (a page by id, no typing), `close_route`,
  /// `pause`, `play` (resume: what the PLAY button does),
  /// `seek {position_ms}`, `state`; queue edits `start_radio {video_id}`
  /// (the UI's radio helper), `play_next {video_id}`, `enqueue {video_id}`,
  /// `move {from, to}`, `remove {position}` (play-order positions).
  /// Returns the state JSON, or `{"error": ...}`.
  Future<String> handle(MethodCall call) async {
    final args = (call.arguments as Map<Object?, Object?>?) ?? const {};
    try {
      switch (call.method) {
        case 'play_youtube':
          // `track_json` (a Track as a JSON string: the bridge passes flat
          // values only) keeps artist ids for the artist-link check.
          final tracks = switch (args['track_json']) {
            final String raw => [Track.fromJson(jsonDecode(raw) as Json)],
            _ => [
              for (final id
                  in (args['video_ids'] as List<Object?>?)?.cast<String>() ??
                      [args['video_id']! as String])
                Track(videoId: id, title: id),
            ],
          };
          await player.playItems([for (final t in tracks) YoutubeItem(t)]);
        case 'next':
          await player.next();
        case 'shown':
          final id = args['video_id']! as String;
          player.trackShown(Track(videoId: id, title: id));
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
        case 'open_artist':
          unawaited(
            openArtist(
              navigatorKey.currentContext!,
              backend: backend,
              artistId: args['artist_id']! as String,
              onPlayTracks: _playTracks,
            ),
          );
        case 'open_channel':
          unawaited(
            openChannel(
              navigatorKey.currentContext!,
              backend: backend,
              channelId: args['channel_id']! as String,
              onPlayTracks: _playTracks,
            ),
          );
        case 'close_route':
          await navigatorKey.currentState!.maybePop();
        case 'pause':
          if (player.playing) await player.togglePlay();
        case 'play':
          if (!player.playing) await player.togglePlay();
        case 'seek':
          final ms = args['position_ms']! as int;
          await player.seek(Duration(milliseconds: ms));
        case 'start_radio':
          await startRadio(player, backend, _track(args));
        case 'play_next':
          await player.insertNext([YoutubeItem(_track(args))]);
        case 'enqueue':
          await player.enqueue([YoutubeItem(_track(args))]);
        case 'move':
          await player.moveItem(args['from']! as int, args['to']! as int);
        case 'remove':
          await player.removeAt(args['position']! as int);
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

  void _playTracks(List<Track> queue, int index) => unawaited(
    player.playItems([for (final t in queue) YoutubeItem(t)], start: index),
  );

  static Track _track(Map<Object?, Object?> args) {
    final id = args['video_id']! as String;
    return Track(videoId: id, title: id);
  }

  /// What the check asserts on: playing, playhead, the current item, where
  /// it plays from (`source`: a file:// URI for a local copy), its
  /// SponsorBlock segments / skips, and the queue: video ids in play order,
  /// the current play position, whether (and which) radio extends it.
  Map<String, Object?> state() {
    final item = player.current;
    final index = player.index;
    return {
      'queue': [for (final e in player.entries) e.item.sponsorVideoId],
      'queue_pos': index == null ? null : player.playOrder.indexOf(index),
      'radio': player.radioActive,
      'radio_tag': player.radioTag,
      'playing': player.playing,
      'position_ms': player.handler.playbackState.value.position.inMilliseconds,
      'processing': player.handler.playbackState.value.processingState.name,
      'title': item?.title,
      'video_id': item?.videoId,
      'source': item == null ? null : '${player.handler.resolvedUri(item)}',
      'segments': [
        for (final s in player.sponsor.segments)
          {
            'category': s.category.wire,
            'action': s.action.name,
            'start_ms': s.start.inMilliseconds,
            'end_ms': s.end.inMilliseconds,
          },
      ],
      'skips': skips,
      'errors': errors,
    };
  }
}
