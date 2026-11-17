/// What counts as a break, and the one call every UI catch makes to report
/// it (the report is uploaded to the PC by the installed `Diagnostics`).
library;

import 'package:tunedeck_backend/src/backend_errors.dart';
import 'package:tunedeck_backend/src/diag/diagnostics.dart';
import 'package:tunedeck_backend/src/diag/error_signature.dart'
    show isConnectionFailure;
import 'package:tunedeck_backend/src/error_text.dart';

// yt-dlp's words for content YouTube does not serve right now (lower
// case): not yet live, removed, private, region- or age-gated, login-only.
// "Sign in to confirm you're not a bot" is absent on purpose: a break.
const List<String> _unservedVideo = [
  'this live event will begin',
  'premieres in',
  'video unavailable',
  'private video',
  'this video has been removed',
  'no longer available',
  'not available in your country',
  'confirm your age',
  'members-only',
  // A tab whose webpage download failed, with cookies set; the core now
  // skips that check (youtubetab:skip=authcheck); this covers an older
  // core.
  'playlists that require authentication',
];

// `not_found` messages that name remote content (an artist or channel id
// with no page); a lost local job or item stays a break.
const List<String> _missingRemote = ['no artist ', 'no channel '];

/// Whether [error] is an expected state rather than a break: logged out, no
/// YouTube on this device, no connection, a video YouTube does not serve, or
/// an artist/channel id with no page. The UI shows it, nothing is reported.
bool isExpectedState(Object error) {
  final e = unwrapError(error);
  if (e is! BackendException) return false;
  return switch (e.code) {
    ErrorCode.notLoggedIn || ErrorCode.youtubeUnavailable => true,
    ErrorCode.network => isConnectionFailure(e),
    ErrorCode.notFound => _missingRemote.any(e.message.startsWith),
    ErrorCode.extractFailed => _unservedVideo.any(
      e.message.toLowerCase().contains,
    ),
    _ => false,
  };
}

/// Reports [error] through `Diagnostics.instance` unless it is an expected
/// state; a missing [stack] becomes the current one. Never throws.
void reportBreak(Object error, StackTrace? stack, {required String where}) {
  if (isExpectedState(error)) return;
  Diagnostics.instance.reportError(
    error,
    stack ?? StackTrace.current,
    where: where,
  );
}
