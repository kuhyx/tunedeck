import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tunedeck/host/channel_cookie_reader.dart';
import 'package:tunedeck/host/channel_latency.dart';
import 'package:tunedeck/host/host_io.dart';
import 'package:tunedeck/host/http_transport.dart';
import 'package:tunedeck/host/method_channel_transport.dart';
import 'package:tunedeck/host/web_token.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('MethodChannelTransport', () {
    const channel = MethodChannel(MethodChannelTransport.name);
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    void answer(Object? Function(MethodCall call) reply) => messenger
        .setMockMethodCallHandler(channel, (call) async => reply(call));

    test('sends method + JSON params and decodes the object', () async {
      late MethodCall seen;
      answer((call) {
        seen = call;
        return '{"version": "1"}';
      });
      final r = await const MethodChannelTransport().call('ytdlp_version', {
        'a': 1,
      });
      expect(r, {'version': '1'});
      expect(seen.method, 'call');
      expect(seen.arguments, {'method': 'ytdlp_version', 'params': '{"a":1}'});
    });

    test('passes the error envelope through for JsonBackend', () async {
      answer((_) => '{"error": {"code": "network", "message": "down"}}');
      final backend = JsonBackend(const MethodChannelTransport());
      await expectLater(
        backend.ytdlpVersion(),
        throwsA(
          isA<BackendException>().having(
            (e) => e.code,
            'code',
            ErrorCode.network,
          ),
        ),
      );
    });

    test('channel failures become internal envelopes', () async {
      Future<String> code(Object? Function(MethodCall) reply) async {
        answer(reply);
        final r = await const MethodChannelTransport().call('x', {});
        return (r['error']! as Json)['code']! as String;
      }

      answer((_) => null);
      expect(await const MethodChannelTransport().call('x', {}), isEmpty);
      expect(await code((_) => '[1]'), 'internal');
      expect(await code((_) => 'not json'), 'internal');
      expect(
        await code((_) => throw PlatformException(code: 'boom')),
        'internal',
      );
      messenger.setMockMethodCallHandler(channel, null);
      final r = await const MethodChannelTransport().call('x', {});
      expect((r['error']! as Json)['code'], 'internal');
    });
  });

  test('ChannelCookieReader reads CookieManager via the channel', () async {
    const channel = MethodChannel(ChannelCookieReader.name);
    String? jar = 'SID=1';
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'cookiesFor');
      expect(call.arguments, 'https://music.youtube.com');
      return jar;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const reader = ChannelCookieReader();
    expect(await reader.cookiesFor('https://music.youtube.com'), 'SID=1');
    jar = '';
    expect(await reader.cookiesFor('https://music.youtube.com'), isNull);
    jar = null;
    expect(await reader.cookiesFor('https://music.youtube.com'), isNull);
  });

  test('ChannelLatency sends one JSON line and survives no listener', () async {
    const sink = ChannelLatency();
    sink.log({'ignored': true}); // no handler yet: dropped, not thrown
    await pumpEventQueue();
    const channel = MethodChannel(ChannelLatency.name);
    final lines = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'log');
      lines.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    sink.log({'event': 'play', 'play_ms': 12});
    await pumpEventQueue();
    expect(lines, ['{"event":"play","play_ms":12}']);
    expect(createHost().latency, isNotNull);
  });

  group('HttpTransport', () {
    final endpoint = Uri.parse('http://127.0.0.1:9/api/call');

    test('posts {method, params} with the token header', () async {
      late http.Request seen;
      final t = HttpTransport(
        endpoint: endpoint,
        token: 'tok',
        client: MockClient((req) async {
          seen = req;
          return http.Response('{"items": []}', 200);
        }),
      );
      expect(await t.call('rss_subscriptions', {'a': 'ż'}), {'items': []});
      expect(seen.method, 'POST');
      expect(seen.url, endpoint);
      expect(seen.headers[HttpTransport.tokenHeader], 'tok');
      expect(jsonDecode(seen.body), {
        'method': 'rss_subscriptions',
        'params': {'a': 'ż'},
      });
    });

    Future<Json> errorFor(MockClientHandler handler) async =>
        (await HttpTransport(
              endpoint: endpoint,
              token: 't',
              client: MockClient(handler),
            ).call('x', {}))['error']!
            as Json;

    test('maps transport failures to envelopes', () async {
      expect(
        (await errorFor(
          (_) async => http.Response('{"error": {"code": "not_found"}}', 404),
        ))['code'],
        'not_found',
      );
      expect(
        (await errorFor((_) async => http.Response('forbidden', 403)))['code'],
        'internal',
      );
      expect(
        (await errorFor((_) async => http.Response('[]', 200)))['code'],
        'internal',
      );
      expect(
        (await errorFor((_) async => throw http.ClientException('x')))['code'],
        'network',
      );
    });

    test('defaults to a real client', () {
      expect(HttpTransport(endpoint: endpoint, token: 't'), isA<Transport>());
    });
  });

  group('web token', () {
    test('reads token from the fragment', () {
      expect(tokenFromFragment('#token=abc'), 'abc');
      expect(tokenFromFragment('token=a%2Fb'), 'a/b');
      expect(tokenFromFragment('#/route?x=1&token=t2'), 't2');
      expect(tokenFromFragment('#token='), isNull);
      expect(tokenFromFragment('#=x&tok'), isNull);
      expect(tokenFromFragment(''), isNull);
    });

    test('mediaUrl targets the wrapper', () {
      expect(
        mediaUrl('/m/a b.m4a', 't').toString(),
        '/media?path=%2Fm%2Fa+b.m4a&token=t',
      );
    });
  });

  test('Android host: channel transport, file URLs, cookie reader', () {
    final host = createHost();
    expect(host.transport, isA<MethodChannelTransport>());
    expect(host.cookieReader, isA<ChannelCookieReader>());
    const track = LocalTrack(
      path: '/data/x.m4a',
      title: 'x',
      source: TrackSource.local,
    );
    expect(host.localUrlFor(track), Uri.file('/data/x.m4a'));
  });

  test('only the listed image hosts go through the wrapper', () {
    for (final cover in [
      'https://i.ytimg.com/vi/a/mq.jpg',
      'https://www.gstatic.com/youtube/media/ytm/images/pbg/a.png',
    ]) {
      final routed = Uri.parse(wrapperCover(cover, 't&k'));
      expect(routed.path, '/cover');
      expect(routed.queryParameters, {'url': cover, 'token': 't&k'});
    }
    for (final url in [
      'https://lh3.googleusercontent.com/a',
      'https://evilytimg.com/a.jpg',
      ':bad',
    ]) {
      expect(wrapperCover(url, 't'), url);
    }
  });
}
