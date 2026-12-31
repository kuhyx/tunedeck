import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck/host/front_end_http.dart';

const _real = '142.251.154.4';

/// A DNS that knows [table] and fails for every other name.
Lookup _dns(Map<String, String> table) => (host) async {
  final ip = table[host];
  if (ip == null) throw SocketException('no address for $host');
  return [InternetAddress(ip)];
};

void main() {
  Future<String> route(String host, Map<String, String> table) =>
      FrontEndHttpOverrides(lookup: _dns(table)).routeFor(host);

  test('sinkholed cover hosts go to a front end', () async {
    for (final host in [
      'i.ytimg.com',
      'yt3.ggpht.com',
      'yt3.googleusercontent.com',
    ]) {
      for (final sink in ['0.0.0.0', '127.0.0.1', '::', '::1']) {
        expect(
          await route(host, {host: sink, 'music.youtube.com': _real}),
          'music.youtube.com',
          reason: '$host -> $sink',
        );
      }
    }
  });

  test('a cover host without an answer goes to the next front end', () async {
    expect(
      await route('i.ytimg.com', {
        'music.youtube.com': '0.0.0.0',
        'www.google.com': _real,
      }),
      'www.google.com',
    );
  });

  test('a cover host that resolves is kept', () async {
    expect(
      await route('i.ytimg.com', {
        'i.ytimg.com': _real,
        'music.youtube.com': _real,
      }),
      'i.ytimg.com',
    );
  });

  test('other hosts are kept, even when sinkholed', () async {
    for (final host in ['allegro.pl', 'notytimg.com', 'www.youtube.com']) {
      expect(
        await route(host, {host: '0.0.0.0', 'music.youtube.com': _real}),
        host,
      );
    }
  });

  test('without any front end the host is kept', () async {
    expect(await route('i.ytimg.com', {}), 'i.ytimg.com');
  });

  test('HttpClient asks the front end for the real host', () async {
    final server = await HttpServer.bind('localhost', 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      request.response.write(request.headers.host);
      request.response.close();
    });
    final client = FrontEndHttpOverrides(
      lookup: _dns({'i.ytimg.com': '0.0.0.0', 'localhost': _real}),
      frontEnds: const ['localhost'],
    ).createHttpClient(null);
    addTearDown(() => client.close(force: true));
    final request = await client.getUrl(
      Uri.parse('http://i.ytimg.com:${server.port}/vi/x/hq.jpg'),
    );
    final response = await request.close();
    final body = await response.map(String.fromCharCodes).join();
    expect(body, 'i.ytimg.com');
  });
}
