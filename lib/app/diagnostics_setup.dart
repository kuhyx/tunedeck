import 'package:flutter/foundation.dart';
import 'package:tunedeck/host/host.dart';
import 'package:tunedeck_backend/diagnostics.dart';

/// Opens the host's diagnostics (in-memory when it has none or it fails to
/// open) and installs it as [Diagnostics.instance].
Future<Diagnostics> startDiagnostics(Host host) async {
  Diagnostics diagnostics;
  try {
    diagnostics =
        await (host.diagnostics?.call() ?? Future.value(MemoryDiagnostics()));
  } on Object catch (e) {
    diagnostics = MemoryDiagnostics()
      ..log('diagnostics unavailable: $e', level: LogLevel.warn);
  }
  Diagnostics.instance = diagnostics..log('started');
  return diagnostics;
}

/// Reports uncaught Flutter and platform errors to [diagnostics]. The
/// handlers that were installed before keep running (console output, and
/// "unhandled" stays unhandled so the engine still logs it).
void installErrorHooks(Diagnostics diagnostics) {
  final previousFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    final library = details.library;
    diagnostics.reportError(
      details.exception,
      details.stack,
      where: library == null ? 'flutter' : 'flutter: $library',
    );
    previousFlutter?.call(details);
  };
  final dispatcher = PlatformDispatcher.instance;
  final previousPlatform = dispatcher.onError;
  dispatcher.onError = (error, stack) {
    diagnostics.reportError(error, stack, where: 'platform');
    return previousPlatform?.call(error, stack) ?? false;
  };
}
