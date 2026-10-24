import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tunedeck/diagnostics/webdav_uploader.dart';

const _cred = UploadCredential(
  url: 'https://kuhy-cloud.duckdns.org',
  user: 'tunedeck',
  password: 'pw',
);

void main() {
  test('PUT with Basic auth to base + path', () async {
    final seen = <http.Request>[];
    final up = WebdavUploader(
      MockClient((r) async {
        seen.add(r);
        return http.Response('', 201);
      }),
    );
    final ok = await up.put(_cred, '/tunedeck-logs/errors/a.md', 'body é');
    expect(ok.ok, isTrue);
    final r = seen.single;
    expect(r.method, 'PUT');
    expect(
      r.url.toString(),
      'https://kuhy-cloud.duckdns.org/tunedeck-logs/errors/a.md',
    );
    expect(
      r.headers[HttpHeaders.authorizationHeader],
      'Basic ${base64Encode(utf8.encode('tunedeck:pw'))}',
    );
    expect(utf8.decode(r.bodyBytes), 'body é');
  });

  test('404/409 creates the parent collections, then retries', () async {
    final calls = <String>[];
    var puts = 0;
    final up = WebdavUploader(
      MockClient((r) async {
        calls.add('${r.method} ${r.url.path}');
        if (r.method == 'PUT')
          return http.Response('', ++puts == 1 ? 409 : 201);
        return http.Response('', r.url.path == '/tunedeck-logs/' ? 405 : 201);
      }),
    );
    final s = await up.put(
      _cred,
      '/tunedeck-logs/logs/d/2026-10-24/x.log',
      'b',
    );
    expect(s.ok, isTrue);
    expect(calls, [
      'PUT /tunedeck-logs/logs/d/2026-10-24/x.log',
      'MKCOL /tunedeck-logs/',
      'MKCOL /tunedeck-logs/logs/',
      'MKCOL /tunedeck-logs/logs/d/',
      'MKCOL /tunedeck-logs/logs/d/2026-10-24/',
      'PUT /tunedeck-logs/logs/d/2026-10-24/x.log',
    ]);
  });

  test(
    'HTTP errors and network failures become a status, never a throw',
    () async {
      final denied = WebdavUploader(
        MockClient((_) async => http.Response('no', 401)),
      );
      final s = await denied.put(_cred, '/tunedeck-logs/errors/a.md', 'b');
      expect(s.ok, isFalse);
      expect(s.message, contains('HTTP 401'));
      final offline = WebdavUploader(
        MockClient(
          (_) async => throw const SocketException(
            'Connection failed (OS Error: Permission denied, errno = 13)',
          ),
        ),
      );
      final f = await offline.put(_cred, '/tunedeck-logs/errors/a.md', 'b');
      expect(f.ok, isFalse);
      expect(f.message, contains('errno = 13'));
      expect(f.message, isNot(contains('pw')));
    },
  );
}
