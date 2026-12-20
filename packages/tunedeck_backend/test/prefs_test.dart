import 'package:test/test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

class _Recorder implements Transport {
  _Recorder(this.reply);
  final Json reply;
  String? method;
  Json? params;

  @override
  Future<Json> call(String method, Json params) async {
    this.method = method;
    this.params = params;
    return reply;
  }
}

Json _settingsJson({bool auto = true, Map<String, Object?>? cats}) => {
  'auto_download': auto,
  'sponsorblock': true,
  'sponsor_categories':
      cats ?? {for (final c in SponsorCategory.values) c.wire: true},
};

void main() {
  test('sponsor_segments parses segments and drops unknown ones', () async {
    final r = _Recorder({
      'segments': [
        {
          'category': 'music_offtopic',
          'action_type': 'mute',
          'start_s': 1.5,
          'end_s': 3,
          'uuid': 'u1',
          'description': null,
        },
        {
          'category': 'chapter',
          'action_type': 'chapter',
          'start_s': 0,
          'end_s': 60,
          'uuid': 'c',
          'description': 'Talk',
        },
        {
          'category': 'new_thing',
          'action_type': 'skip',
          'start_s': 0,
          'end_s': 1,
        },
        {
          'category': 'intro',
          'action_type': 'teleport',
          'start_s': 0,
          'end_s': 1,
        },
      ],
    });
    final segs = await JsonBackend(r).sponsorSegments('v');
    expect(r.method, 'sponsor_segments');
    expect(r.params, {'video_id': 'v'});
    expect(segs, hasLength(2));
    final mute = segs.first;
    expect(mute.category, SponsorCategory.musicOfftopic);
    expect(mute.action, SegmentAction.mute);
    expect(mute.start, const Duration(milliseconds: 1500));
    expect(mute.end, const Duration(seconds: 3));
    expect(mute.uuid, 'u1');
    expect(mute.contains(const Duration(seconds: 2)), isTrue);
    expect(mute.contains(const Duration(seconds: 3)), isFalse);
    expect(segs.last.description, 'Talk');
  });

  test('categories: wire names, labels, which ones auto-skip', () {
    expect(SponsorCategory.values, hasLength(11));
    expect(
      SponsorCategory.parse('poi_highlight'),
      SponsorCategory.poiHighlight,
    );
    expect(SponsorCategory.parse('nope'), isNull);
    expect(
      [
        for (final c in SponsorCategory.values)
          if (c.autoSkip) c.wire,
      ],
      [
        'sponsor',
        'selfpromo',
        'interaction',
        'intro',
        'outro',
        'preview',
        'filler',
        'music_offtopic',
      ],
    );
    expect(SponsorCategory.musicOfftopic.label, 'Non-music section');
  });

  test('settings_get / settings_set round trip', () async {
    final get = _Recorder(_settingsJson(cats: {'intro': false, 'bogus': true}));
    final s = await JsonBackend(get).settings();
    expect(get.method, 'settings_get');
    expect(s.autoDownload, isTrue);
    expect(s.sponsorblock, isTrue);
    expect(s.categoryOn(SponsorCategory.intro), isFalse);
    expect(s.categoryOn(SponsorCategory.outro), isTrue);
    final set = _Recorder(_settingsJson(auto: false));
    final after = await JsonBackend(set).updateSettings(
      autoDownload: false,
      categories: {SponsorCategory.intro: false},
    );
    expect(set.method, 'settings_set');
    expect(set.params, {
      'auto_download': false,
      'sponsor_categories': {'intro': false},
    });
    expect(after.autoDownload, isFalse);
    await JsonBackend(set).updateSettings(sponsorblock: false);
    expect(set.params, {'sponsorblock': false});
    await JsonBackend(set)
        .updateSettings(encoderUrl: 'http://pc:8779', encoderToken: 't');
    expect(set.params, {'encoder_url': 'http://pc:8779', 'encoder_token': 't'});
    final pc = _Recorder({
      ..._settingsJson(),
      'encoder_url': 'http://pc:8779',
      'encoder_token': 't',
    });
    final read = await JsonBackend(pc).settings();
    expect((read.encoderUrl, read.encoderToken), ('http://pc:8779', 't'));
    expect(s.encoderUrl, isEmpty); // an older core without the keys
  });

  test('AppSettings defaults are all on; master switch gates categories', () {
    const d = AppSettings.defaults;
    expect(d.autoDownload, isTrue);
    expect(SponsorCategory.values.every(d.categoryOn), isTrue);
    final off = d.copyWith(sponsorblock: false);
    expect(off.categoryOn(SponsorCategory.sponsor), isFalse);
    final some = d.copyWith(
      autoDownload: false,
      categories: {SponsorCategory.filler: false},
    );
    expect(some.autoDownload, isFalse);
    expect(some.categoryOn(SponsorCategory.filler), isFalse);
    expect(some.categoryOn(SponsorCategory.intro), isTrue);
  });

  test('LocalTrack carries video_id and guid', () {
    final t = LocalTrack.fromJson(const {
      'path': '/m/v.m4a',
      'title': 'T',
      'source': 'youtube',
      'video_id': 'v',
      'guid': null,
    });
    expect((t.videoId, t.guid), ('v', null));
  });

  test('FakeBackend: settings, segments, keyed downloads', () async {
    final fake = FakeBackend();
    expect((await fake.settings()).autoDownload, isTrue);
    final s = await fake.updateSettings(
      autoDownload: false,
      sponsorblock: false,
      categories: {SponsorCategory.intro: false},
    );
    expect((s.autoDownload, s.sponsorblock), (false, false));
    expect((await fake.settings()).categoryOn(SponsorCategory.intro), isFalse);
    expect(await fake.sponsorSegments('fake-1'), isEmpty);
    fake.segments['fake-1'] = [
      SponsorSegment(
        category: SponsorCategory.sponsor,
        action: SegmentAction.skip,
        start: Duration.zero,
        end: const Duration(seconds: 5),
        uuid: 'x',
      ),
    ];
    expect(await fake.sponsorSegments('fake-1'), hasLength(1));
    fake.sponsorError = const BackendException(ErrorCode.network, 'down');
    expect(
      () => fake.sponsorSegments('fake-1'),
      throwsA(isA<BackendException>()),
    );
    await fake.downloadTrack('fake-2');
    final ep = (await fake.rssEpisodes('https://f')).first;
    await fake.downloadEpisode(ep);
    final files = await fake.downloadsList();
    expect(files.first.videoId, 'fake-2');
    expect(files.last.guid, ep.guid);
    expect(
      () => FakeBackend(youtubeAvailable: false).sponsorSegments('fake-1'),
      throwsA(isA<BackendException>()),
    );
  });
}
