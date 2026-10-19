import 'package:test/test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Answers `radio` with [reply]; records every call.
class _Radio implements Transport {
  _Radio(this.reply);
  final Json reply;
  final List<(String, Json)> calls = [];

  @override
  Future<Json> call(String method, Json params) async {
    calls.add((method, params));
    return reply;
  }
}

const _page = {
  'playlist_id': 'RDAMVMseed',
  'tracks': [
    {'video_id': 'v1', 'title': 'One', 'artists': <Object?>[]},
    {'video_id': 'v2', 'title': 'Two', 'artists': <Object?>[]},
  ],
};

void main() {
  test('RadioPage.fromJson: playlist id and tracks', () {
    final page = RadioPage.fromJson(_page);
    expect(page.playlistId, 'RDAMVMseed');
    expect([for (final t in page.tracks) t.videoId], ['v1', 'v2']);
    final empty = RadioPage.fromJson(const {'playlist_id': 'RD'});
    expect(empty.tracks, isEmpty);
  });

  test(
    'JsonBackend.radio: wire name, params, playlist_id only when set',
    () async {
      final t = _Radio(_page);
      final b = JsonBackend(t);
      final first = await b.radio('seed');
      expect(first.tracks, hasLength(2));
      expect(t.calls.last.$1, 'radio');
      expect(t.calls.last.$2, {'video_id': 'seed'});
      final more = await b.radio('v2', playlistId: first.playlistId);
      expect(more.playlistId, 'RDAMVMseed');
      expect(t.calls.last.$2, {'video_id': 'v2', 'playlist_id': 'RDAMVMseed'});
    },
  );

  test('JsonBackend.radio: error reply throws BackendException', () async {
    final b = JsonBackend(
      _Radio(const {
        'error': {'code': 'youtube_unavailable', 'message': 'no'},
      }),
    );
    await expectLater(
      b.radio('seed'),
      throwsA(
        isA<BackendException>().having(
          (e) => e.code,
          'code',
          ErrorCode.youtubeUnavailable,
        ),
      ),
    );
  });

  test(
    'FakeBackend.radio: default page skips the seed, records calls',
    () async {
      final b = FakeBackend();
      final page = await b.radio('fake-2');
      expect(page.playlistId, 'RDAMVMfake-2');
      expect(
        [for (final t in page.tracks) t.videoId],
        ['fake-1', 'fake-3', 'fake-4', 'fake-5'],
      );
      await b.radio('fake-5', playlistId: page.playlistId);
      expect(b.radioCalls, [('fake-2', null), ('fake-5', 'RDAMVMfake-2')]);
      // Every default row is playable.
      for (final t in page.tracks) {
        expect((await b.extractAudio(t.videoId)).url, isNotEmpty);
      }
    },
  );

  test('FakeBackend.radio: canned pages per seed, error, offline', () async {
    final b = FakeBackend();
    const canned = RadioPage(
      playlistId: 'RD-canned',
      tracks: [Track(videoId: 'c1', title: 'C', artists: [])],
    );
    b.radioPages['fake-1'] = canned;
    expect(await b.radio('fake-1'), same(canned));
    expect((await b.radio('fake-3')).playlistId, 'RDAMVMfake-3');
    b.radioError = const BackendException(ErrorCode.network, 'down');
    await expectLater(
      b.radio('fake-1'),
      throwsA(
        isA<BackendException>().having(
          (e) => e.code,
          'code',
          ErrorCode.network,
        ),
      ),
    );
    expect(b.radioCalls.last, ('fake-1', null));
    final offline = FakeBackend(youtubeAvailable: false);
    await expectLater(
      offline.radio('fake-1'),
      throwsA(
        isA<BackendException>().having(
          (e) => e.code,
          'code',
          ErrorCode.youtubeUnavailable,
        ),
      ),
    );
  });
}
