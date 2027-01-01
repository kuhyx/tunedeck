import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/tunedeck_library.dart';

/// [WindowSignIn] through the desktop wrapper's own `login_open` and
/// `login_poll` (`desktop/tunedeck_desktop/login.py`).
class WrapperSignIn implements WindowSignIn {
  /// Calls the wrapper over [transport].
  new(Transport transport) : _backend = JsonBackend(transport);

  final JsonBackend _backend;

  @override
  Future<void> open() => _backend.request('login_open');

  @override
  Future<AuthStatus> poll() async =>
      AuthStatus.fromJson(await _backend.request('login_poll'));
}
