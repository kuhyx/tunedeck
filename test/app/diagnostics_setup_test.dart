import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/bootstrap.dart';
import 'package:tunedeck/app/diagnostics_setup.dart';
import 'package:tunedeck/host/host.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

import '../support/rig.dart';

class _Recorder extends MemoryDiagnostics {
  final List<(Object, String)> reported = [];

  @override
  void reportError(Object error, StackTrace? stack, {String where = 'app'}) =>
      reported.add((error, where));
}

class _NoCore implements Transport {
  @override
  Future<Json> call(String method, Json params) async => switch (method) {
    'capabilities' => const {
      'error': {'code': 'network', 'message': '[Errno 13] denied'},
    },
    'ytdlp_version' => const {'version': '2026.10.15.1'},
    'settings_get' => const {
      'auto_download': false,
      'sponsorblock': false,
      'sponsor_categories': <String, Object?>{},
    },
    _ => const {'items': <Object?>[]},
  };
}

Host _host({Future<Diagnostics> Function()? diagnostics}) => Host(
  transport: _NoCore(),
  localUrlFor: (t) => Uri.file(t.path),
  diagnostics: diagnostics,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('uncaught Flutter and platform errors are reported, previous '
      'handlers still run', () {
    final flutterBefore = FlutterError.onError;
    final platformBefore = PlatformDispatcher.instance.onError;
    final seenFlutter = <FlutterErrorDetails>[];
    final seenPlatform = <Object>[];
    try {
      FlutterError.onError = seenFlutter.add;
      PlatformDispatcher.instance.onError = (e, _) {
        seenPlatform.add(e);
        return true;
      };
      final d = _Recorder();
      installErrorHooks(d);
      final details = FlutterErrorDetails(
        exception: StateError('build'),
        library: 'widgets library',
      );
      FlutterError.onError!(details);
      final handled = PlatformDispatcher.instance.onError!(
        StateError('async'),
        StackTrace.empty,
      );
      expect(d.reported.map((r) => r.$2), [
        'flutter: widgets library',
        'platform',
      ]);
      expect(seenFlutter.single, same(details));
      expect(seenPlatform, hasLength(1));
      expect(handled, isTrue);
    } finally {
      FlutterError.onError = flutterBefore;
      PlatformDispatcher.instance.onError = platformBefore;
    }
  });

  test('without a previous platform handler the error stays unhandled', () {
    final flutterBefore = FlutterError.onError;
    final platformBefore = PlatformDispatcher.instance.onError;
    try {
      PlatformDispatcher.instance.onError = null;
      installErrorHooks(_Recorder());
      expect(
        PlatformDispatcher.instance.onError!(StateError('x'), StackTrace.empty),
        isFalse,
      );
    } finally {
      FlutterError.onError = flutterBefore;
      PlatformDispatcher.instance.onError = platformBefore;
    }
  });

  test('startDiagnostics installs the host one as the instance', () async {
    final before = Diagnostics.instance;
    addTearDown(() => Diagnostics.instance = before);
    final mine = _Recorder();
    expect(await startDiagnostics(_host(diagnostics: () async => mine)), mine);
    expect(Diagnostics.instance, same(mine));
    expect(mine.ring.lines.single.message, 'started');
  });

  test('a host without diagnostics, or a failing one, gets the in-memory '
      'kind', () async {
    final before = Diagnostics.instance;
    addTearDown(() => Diagnostics.instance = before);
    expect(await startDiagnostics(_host()), isA<MemoryDiagnostics>());
    final fallback = await startDiagnostics(
      _host(diagnostics: () async => throw StateError('no files dir')),
    );
    expect(fallback, isA<MemoryDiagnostics>());
    expect(
      (fallback as MemoryDiagnostics).ring.lines.first.message,
      contains('no files dir'),
    );
  });

  testWidgets('bootstrap logs failed core calls and feeds yt-dlp to reports', (
    tester,
  ) async {
    final d = MemoryDiagnostics();
    await bootstrap(
      _host(),
      selfTest: false,
      diagnostics: d,
      startPlayer: (
        backend, {
        required localUrlFor,
        youtubeAvailable,
        localCopyFor,
        downloadAhead,
        sponsorPrefs,
        latency,
        store,
      }) async => fakePlayer(backend, youtube: false),
    );
    expect(
      d.ring.lines.map((l) => l.message),
      contains(startsWith('capabilities failed')),
    );
    expect(await d.ytdlpVersion!(), '2026.10.15.1');
  });
}
