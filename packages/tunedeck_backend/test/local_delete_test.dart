import 'package:test/test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Answers every call with [reply]; records the calls.
class _Recorder implements Transport {
  _Recorder(this.reply);
  final Json reply;
  final List<(String, Json)> calls = [];

  @override
  Future<Json> call(String method, Json params) async {
    calls.add((method, params));
    return reply;
  }
}

void main() {
  test('LocalTrack parses added_at (Unix seconds, UTC) and size_bytes', () {
    final t = LocalTrack.fromJson(const {
      'path': '/m/a.m4a',
      'title': 'A',
      'source': 'youtube',
      'added_at': 1700000000,
      'size_bytes': 4096,
    });
    expect(
      t.addedAt,
      DateTime.fromMillisecondsSinceEpoch(1700000000000).toUtc(),
    );
    expect(t.addedAt!.isUtc, isTrue);
    expect(t.sizeBytes, 4096);
    final old = LocalTrack.fromJson(const {
      'path': '/m/b.m4a',
      'title': 'B',
      'source': 'rss',
    });
    expect(old.addedAt, isNull);
    expect(old.sizeBytes, isNull);
  });

  test('JsonBackend.deleteLocal: delete_local with paths', () async {
    final t = _Recorder(const {'deleted': 2, 'freed_bytes': 300});
    final r = await JsonBackend(t).deleteLocal(['/m/a', '/m/b']);
    expect((r.deleted, r.freedBytes), (2, 300));
    expect(t.calls.single.$1, 'delete_local');
    expect(t.calls.single.$2, {
      'paths': ['/m/a', '/m/b'],
    });
    final failing = JsonBackend(
      _Recorder(const {
        'error': {'code': 'bad_params', 'message': 'not a download'},
      }),
    );
    await expectLater(
      failing.deleteLocal(['/etc/passwd']),
      throwsA(isA<BackendException>()),
    );
  });

  test('JsonBackend downloads view: get (object or null) and set', () async {
    const view = {'sort': 'size', 'desc': true};
    final get = _Recorder(const {'view': view});
    expect(await JsonBackend(get).loadDownloadsView(), view);
    expect(get.calls.single.$1, 'downloads_view_get');
    expect(
      await JsonBackend(_Recorder(const {'view': null})).loadDownloadsView(),
      isNull,
    );
    final set = _Recorder(const {});
    await JsonBackend(set).saveDownloadsView(view);
    expect(set.calls.single.$1, 'downloads_view_set');
    expect(set.calls.single.$2, {'view': view});
  });

  test('FakeBackend: deleteLocal drops listed files, sums sizes', () async {
    final fake = FakeBackend();
    final a = await fake.downloadTrack('fake-1');
    final b = await fake.downloadTrack('fake-2');
    final files = await fake.downloadsList();
    expect(
      files.every((f) => f.sizeBytes != null && f.addedAt != null),
      isTrue,
    );
    final r = await fake.deleteLocal([a.path!]);
    expect(r.deleted, 1);
    expect(r.freedBytes, files.first.sizeBytes);
    expect((await fake.downloadsList()).map((f) => f.path), [b.path]);
    expect(fake.deletedPaths, [a.path]);
    final gone = await fake.deleteLocal(['/nope']);
    expect((gone.deleted, gone.freedBytes), (0, 0));
  });

  test('FakeBackend: in-memory downloads view', () async {
    final fake = FakeBackend();
    expect(await fake.loadDownloadsView(), isNull);
    await fake.saveDownloadsView(const {'query': 'q'});
    expect(await fake.loadDownloadsView(), {'query': 'q'});
    expect(fake.viewSaves, 1);
  });
}
