/// Android's own answer to "is this app's network blocked right now".
library;

/// The default network's blocked status for this app, as Android reports it
/// (`ConnectivityManager.NetworkCallback.onBlockedStatusChanged`: app in the
/// background, Doze, data saver, a lockdown VPN). The Android host keeps it
/// current; error texts read it synchronously.
///
/// It is the real signal: a blocked UID usually fails DNS first
/// (`[Errno 7] No address associated with hostname`), which looks exactly
/// like a network that is down.
abstract final class NetworkBlockedState {
  /// true / false as last reported; null when unknown (no report yet, web,
  /// Android < 10, or the default network was lost).
  static bool? blocked;
}
