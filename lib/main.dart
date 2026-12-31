import 'package:flutter/widgets.dart';
import 'package:tunedeck/app/bootstrap.dart';
import 'package:tunedeck/app/diagnostics_setup.dart';
import 'package:tunedeck/host/host_io.dart'
    if (dart.library.js_interop) 'package:tunedeck/host/host_web.dart';
import 'package:tunedeck/site/start_io.dart'
    if (dart.library.js_interop) 'package:tunedeck/site/start_web.dart';
import 'package:tunedeck/site_app.dart';

/// Entry point: platform host first (on web it must take the `#token=`
/// fragment before anything routes), then diagnostics (so start-up errors
/// are captured too), then the services, then the UI.
// coverage:ignore-line -- needs the platform audio service (tests: bootstrap)
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized(); // coverage:ignore-line
  // coverage:ignore-line -- the public browser build has no host at all
  if (siteApp) return runApp(await startSite());
  prepareNetwork(); // coverage:ignore-line
  final host = createHost(); // coverage:ignore-line
  final diagnostics = await startDiagnostics(host); // coverage:ignore-line
  installErrorHooks(diagnostics); // coverage:ignore-line
  // coverage:ignore-line -- the platform audio service again
  runApp(await bootstrap(host, diagnostics: diagnostics));
}
