import 'package:test/test.dart';
import 'package:tunedeck_backend/diagnostics.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

class _Core implements Transport {
  _Core(this.answer);
  final Future<Json> Function(String method) answer;

  @override
  Future<Json> call(String method, Json params) => answer(method);
}

void main() {
  late MemoryDiagnostics diag;
  setUp(() => diag = MemoryDiagnostics());

  test('successful calls pass through and log nothing', () async {
    final t = LoggingTransport(
      _Core((_) async => {'ok': true}),
      diagnostics: diag,
    );
    expect(await t.call('settings_get', const {}), {'ok': true});
    expect(diag.ring.lines, isEmpty);
  });

  test('error envelopes are logged with method, redacted params, ms', () async {
    final t = LoggingTransport(
      _Core(
        (_) async => {
          'error': {'code': 'network', 'message': '[Errno 13] denied'},
        },
      ),
      diagnostics: diag,
    );
    final r = await t.call('auth_set_cookies', {
      'cookies': 'SAPISID=topsecret',
      'query': 'lofi',
    });
    expect(r['error'], isNotNull, reason: 'envelope is returned untouched');
    final line = diag.ring.lines.single;
    expect(line.level, LogLevel.warn);
    expect(line.where, 'backend');
    expect(line.message, contains('auth_set_cookies failed'));
    expect(line.message, contains('network: [Errno 13] denied'));
    expect(line.message, contains('"query":"lofi"'));
    expect(line.message, matches(RegExp(r'after \d+ ms')));
    expect(line.message, isNot(contains('topsecret')));
  });

  test('a throwing transport is logged and rethrown', () async {
    final t = LoggingTransport(
      _Core((_) async => throw StateError('channel gone')),
      diagnostics: diag,
    );
    await expectLater(t.call('home', const {}), throwsStateError);
    final line = diag.ring.lines.single;
    expect(line.level, LogLevel.error);
    expect(line.message, contains('home threw Bad state: channel gone'));
  });

  test('defaults to the installed Diagnostics.instance', () async {
    final before = Diagnostics.instance;
    addTearDown(() => Diagnostics.instance = before);
    Diagnostics.instance = diag;
    final t = LoggingTransport(
      _Core(
        (_) async => {
          'error': {'code': 'internal', 'message': 'x'},
        },
      ),
    );
    await t.call('home', const {});
    expect(diag.ring.lines, hasLength(1));
  });
}
