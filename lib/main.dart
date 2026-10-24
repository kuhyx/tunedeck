import 'package:flutter/widgets.dart';
import 'package:tunedeck/app/bootstrap.dart';
import 'package:tunedeck/app/diagnostics_setup.dart';
import 'package:tunedeck/host/host_io.dart'
    if (dart.library.js_interop) 'package:tunedeck/host/host_web.dart';

/// Entry point: platform host first (on web it must take the `#token=`
/// fragment before anything routes), then diagnostics (so start-up errors
/// are captured too), then the services, then the UI.
// coverage:ignore-start -- needs the platform audio service (tests: bootstrap)
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final host = createHost();
  final diagnostics = await startDiagnostics(host);
  installErrorHooks(diagnostics);
  runApp(await bootstrap(host, diagnostics: diagnostics));
}
// coverage:ignore-end
