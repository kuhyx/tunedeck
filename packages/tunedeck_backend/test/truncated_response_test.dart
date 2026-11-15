// Regression for error 433d837ad6a5: a cold Home load whose HTTP body was
// cut short ("Response ended prematurely") showed "No connection" although
// a second attempt succeeds. Read-only calls retry such a truncation once.
import 'package:test/test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

Json _err(String message) => {
  'error': {'code': 'network', 'message': message},
};

/// Answers each call with the next queued reply; counts calls.
class _Scripted implements Transport {
  _Scripted(this.replies);
  final List<Json> replies;
  int calls = 0;

  @override
  Future<Json> call(String method, Json params) async {
    final i = calls < replies.length ? calls : replies.length - 1;
    calls++;
    return replies[i];
  }
}

const _truncated = 'Response ended prematurely';
const _home = {
  'sections': [
    {'title': 'Quick picks', 'items': <Json>[]},
  ],
};

void main() {
  test('home retries a truncated read once and returns sections', () async {
    final t = _Scripted([_err(_truncated), _home]);
    final sections = await JsonBackend(t).home();
    expect(sections.single.title, 'Quick picks');
    expect(t.calls, 2);
  });

  test('a second truncation surfaces unchanged after 2 calls', () async {
    final t = _Scripted([_err(_truncated), _err(_truncated)]);
    await expectLater(
      JsonBackend(t).home(),
      throwsA(
        isA<BackendException>()
            .having((e) => e.code, 'code', ErrorCode.network)
            .having((e) => e.message, 'message', _truncated),
      ),
    );
    expect(t.calls, 2);
  });

  test('a write (rate_song) is never retried', () async {
    final t = _Scripted([_err(_truncated), const {}]);
    await expectLater(
      JsonBackend(t).rateSong('v1', Rating.like),
      throwsA(isA<BackendException>()),
    );
    expect(t.calls, 1);
  });

  test('a non-truncation network error (DNS) is not retried', () async {
    final t = _Scripted([
      _err('Failed to resolve music.youtube.com'),
      _home,
    ]);
    await expectLater(
      JsonBackend(t).home(),
      throwsA(isA<BackendException>()),
    );
    expect(t.calls, 1);
  });

  test('isTruncatedRead matches the urllib3/http.client wordings', () {
    for (final m in [
      _truncated,
      "('Connection aborted.', RemoteDisconnected('Remote end closed "
          "connection without response'))",
      'IncompleteRead(512 bytes read, 100 more expected)',
    ]) {
      expect(isTruncatedRead(m), isTrue, reason: m);
    }
    expect(isTruncatedRead('timed out'), isFalse);
  });
}
