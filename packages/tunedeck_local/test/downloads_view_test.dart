import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

final DateTime now = DateTime.utc(2026, 10, 20);

LocalTrack t(
  String title, {
  String? artist,
  int? size,
  int? dur,
  int? day,
  TrackSource source = TrackSource.youtube,
  String? album,
}) => LocalTrack(
  path: '/m/$title',
  title: title,
  artist: artist,
  album: album,
  source: source,
  sizeBytes: size,
  durationS: dur,
  addedAt: day == null ? null : DateTime.utc(2026, 10, day),
);

List<String> titles(List<LocalTrack> files, DownloadsView v) => [
  for (final f in applyView(files, v, DownloadQuery.parse(v.query, now: now)))
    f.title,
];

void main() {
  final files = [
    t('b', artist: 'Zed', size: 300, dur: 30, day: 3),
    t('A', artist: 'yan', size: 100, dur: 300, day: 1),
    t('c', size: 200, day: 2),
    t('d', artist: 'Xu'),
  ];

  test('default view: newest first', () {
    expect(DownloadsView.initial.sort, DownloadSort.added);
    expect(DownloadsView.initial.desc, isTrue);
    expect(titles(files, DownloadsView.initial), ['b', 'c', 'A', 'd']);
  });

  test('every key, both directions; unknown values always last', () {
    String run(DownloadSort s, {required bool desc}) => titles(
      files,
      DownloadsView.initial.copyWith(sort: s, desc: desc),
    ).join();
    expect(run(DownloadSort.size, desc: true), 'bcAd');
    expect(run(DownloadSort.size, desc: false), 'Acbd');
    expect(run(DownloadSort.duration, desc: true), 'Abcd');
    expect(run(DownloadSort.duration, desc: false), 'bAcd');
    expect(run(DownloadSort.added, desc: false), 'Acbd');
    expect(run(DownloadSort.title, desc: false), 'Abcd');
    expect(run(DownloadSort.title, desc: true), 'dcbA');
    expect(run(DownloadSort.artist, desc: false), 'dAbc');
    expect(run(DownloadSort.artist, desc: true), 'bAdc');
  });

  test('ties fall back to title, then path (stable)', () {
    final tied = [t('z', size: 5), t('m', size: 5), t('a', size: 5)];
    final v = DownloadsView.initial.copyWith(sort: DownloadSort.size);
    expect(titles(tied, v), ['a', 'm', 'z']);
  });

  test('kinds filter (empty = all) and the query combine', () {
    final mixed = [
      t('song', album: 'LP', size: 5),
      t('video', size: 50),
      t('ep', source: TrackSource.rss, size: 500),
    ];
    final pods = DownloadsView.initial.copyWith(kinds: {DownloadKind.podcast});
    expect(titles(mixed, pods), ['ep']);
    final yt = DownloadsView.initial.copyWith(
      kinds: {DownloadKind.ytMusic, DownloadKind.youtube},
      query: 'size>10',
    );
    expect(titles(mixed, yt), ['video']);
  });

  test('JSON round trip; unknown or broken values fall back', () {
    final v = DownloadsView.initial.copyWith(
      query: 'size>1G',
      sort: DownloadSort.size,
      desc: false,
      kinds: {DownloadKind.podcast, DownloadKind.local},
    );
    final back = DownloadsView.fromJson(v.toJson());
    expect(back.query, 'size>1G');
    expect(back.sort, DownloadSort.size);
    expect(back.desc, isFalse);
    expect(back.kinds, {DownloadKind.podcast, DownloadKind.local});
    expect(v.toJson()['kinds'], ['podcast', 'local']);
    final junk = DownloadsView.fromJson(const {
      'query': 5,
      'sort': 'popularity',
      'desc': 'yes',
      'kinds': ['podcast', 'vinyl', 3],
    });
    expect(junk.query, '');
    expect(junk.sort, DownloadSort.added);
    expect(junk.desc, isTrue);
    expect(junk.kinds, {DownloadKind.podcast});
    expect(DownloadsView.fromJson(null).sort, DownloadSort.added);
  });
}
