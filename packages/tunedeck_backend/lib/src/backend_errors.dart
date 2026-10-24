/// The typed failures the core answers with (`{error: {code, message}}`).
library;

/// Error codes from the contract; unknown codes map to [internal].
enum ErrorCode {
  /// Host has no YouTube access (desktop, by design).
  youtubeUnavailable('youtube_unavailable'),

  /// Method needs YouTube Music cookies.
  notLoggedIn('not_logged_in'),

  /// Network failure.
  network('network'),

  /// yt-dlp could not resolve a stream.
  extractFailed('extract_failed'),

  /// Caller sent invalid params.
  badParams('bad_params'),

  /// Unknown id / path.
  notFound('not_found'),

  /// Anything else.
  internal('internal');

  new(this.wire);

  /// Wire name.
  final String wire;

  /// Maps a wire name, defaulting to [internal].
  static ErrorCode parse(Object? wire) =>
      values.firstWhere((c) => c.wire == wire, orElse: () => internal);
}

/// A typed failure returned by the core.
class BackendException implements Exception {
  /// Creates an exception.
  const new(this.code, this.message);

  /// Machine-readable code.
  final ErrorCode code;

  /// Human-readable message.
  final String message;

  @override
  String toString() => 'BackendException(${code.wire}): $message';
}
