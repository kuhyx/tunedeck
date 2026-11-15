/// Turns whatever a backend call threw into text: the user-facing one and
/// the raw one (bug reports), shared by every UI package.
library;

import 'dart:async';

import 'package:tunedeck_backend/src/backend_errors.dart';
import 'package:tunedeck_backend/src/network_blocked_state.dart';

/// Shown for a network error Android raised against the app itself
/// ([NetworkBlockedState], or EACCES / EPERM on the socket), not a network
/// that is down.
const String networkBlockedText =
    "Android blocked tunedeck's network (app in background, battery "
    'saver/Doze, data saver, or the VPN). Open the app and tap Retry.';

// What Python's socket layer says when the OS refuses the app a socket.
const List<String> _blockedMarkers = [
  'Errno 13',
  'Permission denied',
  'EACCES',
  'EPERM',
  'Operation not permitted',
];

/// The error a [ParallelWaitError] (from `(a, b).wait` or `[...].wait`)
/// wraps: the first one that failed, unwrapped all the way down. Any other
/// [error] is returned unchanged.
Object unwrapError(Object error) {
  var e = error;
  while (e is ParallelWaitError || e is AsyncError) {
    final inner = switch (e) {
      final AsyncError a => a.error,
      final ParallelWaitError<Object?, Object?> p => _firstOf(p.errors),
      _ => null,
    };
    if (inner == null) return e;
    e = inner;
  }
  return e;
}

// `errors` is a list for iterable waits and a record for record waits;
// records cannot be iterated, so the arities in use are matched one by one.
Object? _firstOf(Object? errors) {
  final all = switch (errors) {
    final Iterable<Object?> list => list.toList(),
    (final a, final b) => [a, b],
    (final a, final b, final c) => [a, b, c],
    (final a, final b, final c, final d) => [a, b, c, d],
    (final a, final b, final c, final d, final e) => [a, b, c, d, e],
    _ => const <Object?>[],
  };
  for (final e in all) {
    if (e is AsyncError) return e.error;
    if (e != null) return e;
  }
  return null;
}

// What urllib3 / http.client say when the server cut the HTTP exchange short
// mid-response (transient; a fresh request normally succeeds).
const List<String> _truncatedMarkers = [
  'ended prematurely',
  'Remote end closed',
  'IncompleteRead',
  'Connection aborted',
];

/// Whether a core `network` [message] describes a truncated HTTP read
/// rather than an unreachable network (DNS, timeout, offline).
bool isTruncatedRead(String message) =>
    _truncatedMarkers.any(message.contains);

/// Whether [error] is a network-coded backend failure.
bool isNetworkError(Object error) {
  final e = unwrapError(error);
  return e is BackendException && e.code == ErrorCode.network;
}

/// Whether [error] is a network failure the OS imposed on the app
/// (background restrictions, Doze, data saver, VPN): Android says the
/// default network is blocked ([NetworkBlockedState]), or the socket was
/// refused with EACCES / EPERM.
bool isNetworkBlocked(Object error) {
  if (!isNetworkError(error)) return false;
  if (NetworkBlockedState.blocked ?? false) return true;
  final e = unwrapError(error) as BackendException;
  return _blockedMarkers.any(e.message.contains);
}

/// One line for the user: [networkBlockedText] for a blocked network, else
/// the core's message (or the error's own text).
String describeError(Object error) {
  final e = unwrapError(error);
  if (isNetworkBlocked(e)) return networkBlockedText;
  return e is BackendException ? e.message : '$e';
}

/// The unwrapped error verbatim, code included (bug reports, logs).
String rawErrorText(Object error) => '${unwrapError(error)}';
