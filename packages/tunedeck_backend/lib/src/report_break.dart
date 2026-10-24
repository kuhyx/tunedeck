/// What counts as a break, and the one call every UI catch makes to report
/// it (the report is uploaded to the PC by the installed `Diagnostics`).
library;

import 'package:tunedeck_backend/src/backend_errors.dart';
import 'package:tunedeck_backend/src/diag/diagnostics.dart';
import 'package:tunedeck_backend/src/error_text.dart';

/// Whether [error] is an expected state (logged out, no YouTube on this
/// device) rather than a break: the UI shows a banner, nothing is reported.
bool isExpectedState(Object error) {
  final e = unwrapError(error);
  return e is BackendException &&
      (e.code == ErrorCode.notLoggedIn ||
          e.code == ErrorCode.youtubeUnavailable);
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
