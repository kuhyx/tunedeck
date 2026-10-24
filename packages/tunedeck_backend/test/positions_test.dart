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
  test('JsonBackend.loadPosition: position_get, ms or null', () async {
    final t = _Recorder(const {'position_ms': 323000});
    expect(
      await JsonBackend(t).loadPosition('rss:g'),
      const Duration(minutes: 5, seconds: 23),
    );
    expect(t.calls.single.$1, 'position_get');
    expect(t.calls.single.$2, {'key': 'rss:g'});
    final none = _Recorder(const {'position_ms': null});
    expect(await JsonBackend(none).loadPosition('rss:g'), isNull);
  });

  test('JsonBackend.savePosition: position_set in ms, null clears', () async {
    final t = _Recorder(const {});
    final b = JsonBackend(t);
    await b.savePosition('yt:v', const Duration(milliseconds: 61500));
    await b.savePosition('yt:v', null);
    expect([for (final c in t.calls) c.$1], ['position_set', 'position_set']);
    expect(
      [for (final c in t.calls) c.$2],
      [
        {'key': 'yt:v', 'position_ms': 61500},
        {'key': 'yt:v', 'position_ms': null},
      ],
    );
  });

  test('FakeBackend: in-memory positions, null clears', () async {
    final fake = FakeBackend();
    expect(await fake.loadPosition('k'), isNull);
    await fake.savePosition('k', const Duration(seconds: 9));
    expect(await fake.loadPosition('k'), const Duration(seconds: 9));
    expect(fake.positions, {'k': const Duration(seconds: 9)});
    await fake.savePosition('k', null);
    expect(fake.positions, isEmpty);
    expect(fake.positionLookups, ['k', 'k']);
  });
}
