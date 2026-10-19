import 'package:test/test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Answers every call with [reply]; records the calls.
class _Echo implements Transport {
  _Echo(this.reply);
  final Json reply;
  final List<(String, Json)> calls = [];

  @override
  Future<Json> call(String method, Json params) async {
    calls.add((method, params));
    return reply;
  }
}

void main() {
  group('StreamInfo.ai_dub', () {
    test('parsed when present', () {
      final s = StreamInfo.fromJson(const {
        'url': 'u',
        'title': 't',
        'ai_dub': true,
      });
      expect(s.aiDub, isTrue);
    });

    test('old JSON without it (or null) means false', () {
      expect(
        StreamInfo.fromJson(const {'url': 'u', 'title': 't'}).aiDub,
        isFalse,
      );
      expect(
        StreamInfo.fromJson(const {'url': 'u', 'title': 't', 'ai_dub': null})
            .aiDub,
        isFalse,
      );
    });
  });

  group('LocalTrack audio-track fields', () {
    test('parsed when present', () {
      final t = LocalTrack.fromJson(const {
        'path': '/m/v.m4a',
        'title': 'V',
        'source': 'youtube',
        'video_id': 'v',
        'itag': 140,
        'audio_track_id': 'en-US.4',
        'acont': 'dubbed-auto',
        'filesize': 3456789,
        'ai_dub': true,
      });
      expect(
        (t.itag, t.audioTrackId, t.acont, t.filesize, t.aiDub),
        (140, 'en-US.4', 'dubbed-auto', 3456789, true),
      );
    });

    test('old JSON (fields absent or null) still parses, ai_dub false', () {
      final old = LocalTrack.fromJson(const {
        'path': '/m/o.m4a',
        'title': 'O',
        'source': 'youtube',
      });
      expect(
        (old.itag, old.audioTrackId, old.acont, old.filesize, old.aiDub),
        (null, null, null, null, false),
      );
      final nulls = LocalTrack.fromJson(const {
        'path': '/m/n.m4a',
        'title': 'N',
        'source': 'rss',
        'itag': null,
        'audio_track_id': null,
        'acont': null,
        'filesize': null,
        'ai_dub': null,
      });
      expect(nulls.aiDub, isFalse);
    });
  });

  group('audit_downloads', () {
    test('JsonBackend maps name, empty params and the counts', () async {
      final t = _Echo(const {
        'checked': 7,
        'redownloaded': 2,
        'retagged': 3,
        'flagged': 1,
      });
      final r = await JsonBackend(t).auditDownloads();
      expect(t.calls.single.$1, 'audit_downloads');
      expect(t.calls.single.$2, isEmpty);
      expect(r.skipped, isFalse);
      expect((r.checked, r.redownloaded, r.retagged, r.flagged), (7, 2, 3, 1));
    });

    test('once: true is sent; a skipped answer may omit the counts', () async {
      final t = _Echo(const {'skipped': true});
      final r = await JsonBackend(t).auditDownloads(once: true);
      expect(t.calls.single.$2, {'once': true});
      expect(
        (r.skipped, r.checked, r.redownloaded, r.flagged),
        (true, 0, 0, 0),
      );
    });

    test('a core without the method answers bad_params, not a crash', () {
      final t = _Echo(const {
        'error': {
          'code': 'bad_params',
          'message': "unknown method 'audit_downloads'",
        },
      });
      expect(
        JsonBackend(t).auditDownloads(),
        throwsA(
          isA<BackendException>().having(
            (e) => e.code,
            'code',
            ErrorCode.badParams,
          ),
        ),
      );
    });

    test('FakeBackend answers counts, or the configured error', () async {
      final b = FakeBackend();
      expect((await b.auditDownloads()).checked, 0);
      b.auditResult = const AuditResult(
        checked: 4,
        redownloaded: 1,
        retagged: 2,
        flagged: 1,
      );
      final r = await b.auditDownloads();
      expect((r.checked, r.redownloaded, r.retagged, r.flagged), (4, 1, 2, 1));
      expect(b.audits, 2);
      await b.auditDownloads(once: true);
      expect(b.auditModes, [false, false, true]);
      b.auditError = const BackendException(ErrorCode.badParams, 'unknown');
      await expectLater(b.auditDownloads(), throwsA(isA<BackendException>()));
      expect(b.audits, 4);
    });
  });

  test('FakeBackend.aiDubbed flags streams and downloads', () async {
    final b = FakeBackend()..aiDubbed.add('fake-2');
    expect((await b.extractAudio('fake-1')).aiDub, isFalse);
    expect((await b.extractAudio('fake-2')).aiDub, isTrue);
    await b.downloadTrack('fake-1');
    await b.downloadTrack('fake-2');
    final files = await b.downloadsList();
    expect([for (final f in files) f.aiDub], [false, true]);
    expect(files.last.acont, 'dubbed-auto');
  });
}
