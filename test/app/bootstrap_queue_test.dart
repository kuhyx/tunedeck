import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/app/app.dart';
import 'package:tunedeck/app/bootstrap.dart';
import 'package:tunedeck/app/queue_store.dart';
import 'package:tunedeck/host/host.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

import '../support/rig.dart';

/// A core with a saved queue (one local file); records `queue_set`.
class _Core implements Transport {
  final List<Json> saved = [];

  @override
  Future<Json> call(String method, Json params) async {
    if (method == 'queue_set') saved.add(params['snapshot']! as Json);
    return switch (method) {
      'capabilities' => {'youtube_available': false},
      'queue_get' => {
        'snapshot': const QueueSnapshot(
          items: [LocalItem(localTrack)],
          index: 0,
          position: Duration(seconds: 3),
        ).toJson(),
      },
      'settings_get' => const {
        'auto_download': false,
        'sponsorblock': true,
        'sponsor_categories': <String, Object?>{},
      },
      _ => const {'items': <Object?>[]},
    };
  }
}

void main() {
  testWidgets('bootstrap persists through the core and restores, paused', (
    tester,
  ) async {
    final core = _Core();
    late PlayerController made;
    QueueStore? given;
    final app = await bootstrap(
      Host(transport: core, localUrlFor: (t) => Uri.file(t.path)),
      selfTest: false,
      startPlayer:
          (
            backend, {
            required localUrlFor,
            youtubeAvailable,
            localCopyFor,
            downloadAhead,
            sponsorPrefs,
            latency,
            store,
          }) async {
            given = store;
            return made = fakePlayer(backend, youtube: false);
          },
    ) as TunedeckApp;
    addTearDown(() async {
      app.downloads.dispose();
      made.dispose();
      await made.handler.dispose();
    });
    expect(given, isA<BackendQueueStore>());
    await tester.pump();
    expect(made.current?.title, 'Local A');
    expect(made.playing, isFalse);
    await given!.save(made.handler.snapshot);
    expect(core.saved.single['items'], hasLength(1));
  });
}
