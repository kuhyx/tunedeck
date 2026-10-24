import 'package:test/test.dart';
import 'package:tunedeck_backend/diagnostics.dart';

void main() {
  test('Cookie / Set-Cookie / Authorization headers lose their values', () {
    const text =
        'GET /browse\n'
        'Cookie: SAPISID=abc; HSID=def\n'
        '  set-cookie: LOGIN_INFO=xyz; Path=/\n'
        'Authorization: SAPISIDHASH 123_deadbeef\n'
        'User-Agent: kept';
    final out = redact(text);
    expect(out, contains('Cookie: [REDACTED]'));
    expect(out, contains('set-cookie: [REDACTED]'));
    expect(out, contains('Authorization: [REDACTED]'));
    expect(out, contains('User-Agent: kept'));
    for (final secret in ['abc', 'def', 'xyz', 'deadbeef']) {
      expect(out, isNot(contains(secret)));
    }
  });

  test('headers inside a Python dict / JSON repr are redacted too', () {
    const text =
        "{'Cookie': 'SAPISID=s1; a=b', \"authorization\": \"Basic dXNlcg==\"}";
    final out = redact(text);
    expect(out, isNot(contains('s1')));
    expect(out, isNot(contains('dXNlcg')));
    expect(out, contains("'Cookie': '[REDACTED]'"));
  });

  test('auth cookie values anywhere in the text', () {
    const text =
        'jar SAPISID=aaa1; __Secure-3PAPISID=bbb2; LOGIN_INFO=ccc3; '
        'PREF=keep; __Secure-1PSIDTS=ddd4';
    final out = redact(text);
    expect(out, contains('SAPISID=[REDACTED]'));
    expect(out, contains('__Secure-3PAPISID=[REDACTED]'));
    expect(out, contains('LOGIN_INFO=[REDACTED]'));
    expect(out, contains('PREF=keep'));
    for (final secret in ['aaa1', 'bbb2', 'ccc3', 'ddd4']) {
      expect(out, isNot(contains(secret)));
    }
  });

  test('po_token / visitor_data values in kwargs, JSON and URLs', () {
    const text =
        'po_token=MnQx_abc visitor_data: "Cgt2aXM" '
        '{"visitorData": "CgtZZZ", "poToken": "QQQ"} '
        'https://x/videoplayback?pot=PPP&itag=251';
    final out = redact(text);
    for (final secret in ['MnQx_abc', 'Cgt2aXM', 'CgtZZZ', 'QQQ', 'PPP']) {
      expect(out, isNot(contains(secret)));
    }
    expect(out, contains('itag=251'));
  });

  test('extra secrets (the upload password) are replaced literally', () {
    final out = redact('login hunter2 failed', secrets: ['hunter2', '']);
    expect(out, 'login [REDACTED] failed');
  });

  test('search queries and titles stay', () {
    const text = 'search_music query="lofi beats" title: Never Gonna';
    expect(redact(text), text);
  });

  test('redactParams masks secret keys recursively, keeps the rest', () {
    final out = redactParams({
      'cookies': 'SAPISID=x',
      'query': 'lofi',
      'nested': {
        'password': 'p',
        'list': [
          {'po_token': 't'},
        ],
      },
    });
    expect(out, {
      'cookies': '[REDACTED]',
      'query': 'lofi',
      'nested': {
        'password': '[REDACTED]',
        'list': [
          {'po_token': '[REDACTED]'},
        ],
      },
    });
  });
}
