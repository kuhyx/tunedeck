/// Diagnostics: the app log, redaction, error signatures, the
/// copy-for-Claude report and the `Diagnostics.instance` hook.
library;

export 'src/diag/diagnostics.dart';
export 'src/diag/error_signature.dart'
    show
        classifyError,
        errorMessage,
        errorSignature,
        errorTypeName,
        firstAppFrame,
        networkClass,
        normalizeMessage;
export 'src/diag/log_ring.dart';
export 'src/diag/logging_transport.dart';
export 'src/diag/memory_diagnostics.dart';
export 'src/diag/redact.dart';
export 'src/diag/report_builder.dart';
export 'src/diag/sha1.dart';
export 'src/error_text.dart' show networkBlockedText;
