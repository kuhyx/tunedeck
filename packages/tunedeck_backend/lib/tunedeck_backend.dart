/// Dart mirror of the tunedeck core API contract (see DOCS-api.md).
library;

export 'src/backend.dart';
export 'src/browse_models.dart';
export 'src/cover_route.dart';
// The error-report hook, for widgets that only import this library; the
// rest of diagnostics is in package:tunedeck_backend/diagnostics.dart.
export 'src/diag/diagnostics.dart' show Diagnostics;
export 'src/diag/error_signature.dart' show isConnectionFailure;
export 'src/error_text.dart';
export 'src/json_backend.dart';
export 'src/local_models.dart';
export 'src/music_models.dart';
export 'src/network_blocked_state.dart';
export 'src/report_break.dart';
export 'src/sponsor_models.dart';
// Test-only fake (see its library doc); still exported so every package's
// widget tests reach it through this one import.
export 'src/test/fake_backend.dart';
