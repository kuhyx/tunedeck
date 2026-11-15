/// Truncated reads (error 433d837ad6a5) of read-only methods retry once.
library;

import 'package:tunedeck_backend/src/backend.dart';
import 'package:tunedeck_backend/src/error_text.dart';

const Set<String> _readOnly = {
  'capabilities',
  'ytdlp_version',
  'auth_status',
  'home',
  'liked_songs',
  'library_playlists',
  'playlist',
  'search_music',
  'search_youtube',
  'browse',
  'video_details',
  'radio',
  'artist',
  'artist_section',
  'channel',
  'extract_audio',
  'download_status',
  'downloads_list',
  'rss_search',
  'rss_subscriptions',
  'rss_episodes',
  'sponsor_segments',
};

/// Whether [method], failing with [code] and [message], is retried once.
bool retriesTruncatedRead(String method, ErrorCode code, String message) =>
    code == ErrorCode.network &&
    _readOnly.contains(method) &&
    isTruncatedRead(message);
