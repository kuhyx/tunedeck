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

const Json _snap = {
  'items': <Object?>[],
  'index': 0,
  'position_us': 0,
  'radio_tag': null,
};

void main() {
  test('JsonBackend.loadQueue: queue_get, snapshot or null', () async {
    final t = _Recorder(const {'snapshot': _snap});
    expect(await JsonBackend(t).loadQueue(), _snap);
    expect(t.calls.single.$1, 'queue_get');
    expect(t.calls.single.$2, isEmpty);
    expect(
      await JsonBackend(_Recorder(const {'snapshot': null})).loadQueue(),
      isNull,
    );
  });

  test('JsonBackend.saveQueue: queue_set with the snapshot', () async {
    final t = _Recorder(const {});
    await JsonBackend(t).saveQueue(_snap);
    expect(t.calls.single.$1, 'queue_set');
    expect(t.calls.single.$2, {'snapshot': _snap});
    final failing = JsonBackend(
      _Recorder(const {
        'error': {'code': 'internal', 'message': 'disk full'},
      }),
    );
    await expectLater(
      failing.saveQueue(_snap),
      throwsA(isA<BackendException>()),
    );
  });

  test('FakeBackend: in-memory queue snapshot, save count, error', () async {
    final fake = FakeBackend();
    expect(await fake.loadQueue(), isNull);
    await fake.saveQueue(_snap);
    expect(await fake.loadQueue(), _snap);
    expect(fake.savedQueue, _snap);
    expect(fake.queueSaves, 1);
    fake.queueError = const BackendException(ErrorCode.internal, 'boom');
    expect(fake.loadQueue, throwsA(isA<BackendException>()));
    expect(() => fake.saveQueue(_snap), throwsA(isA<BackendException>()));
    expect(fake.queueSaves, 1);
  });
}
