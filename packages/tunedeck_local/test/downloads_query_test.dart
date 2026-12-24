import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

final DateTime now = DateTime.utc(2026, 10, 20, 12);

LocalTrack t(
  String title, {
  String? artist,
  String? album,
  TrackSource source = TrackSource.youtube,
  int? size,
  int? dur,
  DateTime? added,
  bool dub = false,
  String? path,
}) => LocalTrack(
  path: path ?? '/m/$title.m4a',
  title: title,
  artist: artist,
  album: album,
  source: source,
  sizeBytes: size,
  durationS: dur,
  addedAt: added,
  aiDub: dub,
);

DownloadQuery q(String text) => DownloadQuery.parse(text, now: now);

List<String> hits(String text, List<LocalTrack> files) {
  final query = q(text);
  expect(query.errors, isEmpty, reason: '"$text": ${query.errors}');
  return [
    for (final f in files)
      if (query.matches(f)) f.title,
  ];
}

void main() {
  group('bare words', () {
    final files = [
      t('Blue Monday', artist: 'New Order', album: 'Power'),
      t('Talk', artist: 'Pod Folk', source: TrackSource.rss),
      t('Other'),
    ];
    test('empty query matches everything', () {
      expect(q('').isEmpty, isTrue);
      expect(hits('   ', files), ['Blue Monday', 'Talk', 'Other']);
    });
    test('each word must hit title, artist or album (case-insensitive)', () {
      expect(hits('blue', files), ['Blue Monday']);
      expect(hits('order', files), ['Blue Monday']);
      expect(hits('POWER', files), ['Blue Monday']);
      expect(hits('blue talk', files), isEmpty);
    });
    test('quoted phrase, negation', () {
      expect(hits('"blue monday"', files), ['Blue Monday']);
      expect(hits('"monday blue"', files), isEmpty);
      expect(hits('-blue', files), ['Talk', 'Other']);
      expect(hits('"re:zero"', [t('Re:Zero OST')]), ['Re:Zero OST']);
    });
  });

  group('a search for a name is never empty', () {
    final files = [
      t('Blue Monday', artist: 'New Order', size: 5),
      t('Talk', artist: 'Pod Folk', source: TrackSource.rss, size: 500),
      t('Other', size: 50),
    ];
    List<String> picked(String text) => [
      for (final f in q(text).pick(files)) f.title,
    ];
    test('what fits as typed is all there is', () {
      expect(picked('blue'), ['Blue Monday']);
      expect(picked(''), ['Blue Monday', 'Talk', 'Other']);
    });
    test('a slip of the finger still finds it', () {
      expect(picked('bleu'), ['Blue Monday']);
      expect(picked('title:tlak'), ['Talk']);
      expect(picked('artist:"nwe order"'), ['Blue Monday']);
      expect(picked('path:othre'), ['Other']);
    });
    test('nonsense gives the closest', () {
      expect(picked('xqzwxqzw'), isNotEmpty);
      expect(picked('blue talk'), isNotEmpty);
    });
    test('the other terms stay strict', () {
      expect(picked('bleu size>10'), isNot(contains('Blue Monday')));
      expect(picked('bleu size>10'), isNotEmpty);
      expect(picked('xqzw -talk size>10'), ['Other']);
      expect(picked('size>900'), isEmpty);
      expect(picked('bleu size>900'), isEmpty);
      expect(picked('title=blu'), isEmpty);
    });
  });

  group('text keys', () {
    final files = [
      t('Song A', artist: 'Foo Fighters', album: 'Echoes'),
      t('Song B', artist: 'Bar', album: 'Foo'),
      t('Baz baz', path: '/sdcard/x/Baz.mp3'),
    ];
    test('artist / title / album substring; = is exact', () {
      expect(hits('artist:foo', files), ['Song A']);
      expect(hits('album:foo', files), ['Song B']);
      expect(hits('title:"song b"', files), ['Song B']);
      expect(hits('artist=bar', files), ['Song B']);
      expect(hits('artist=ba', files), isEmpty);
      expect(hits('path:sdcard', files), ['Baz baz']);
      expect(hits('-artist:foo', files), ['Song B', 'Baz baz']);
    });
    test('aliases', () {
      expect(hits('by:foo', files), ['Song A']);
      expect(hits('name:baz', files), ['Baz baz']);
      expect(hits('file:sdcard', files), ['Baz baz']);
    });
    test('missing artist never matches artist:', () {
      expect(hits('artist:a', [t('x')]), isEmpty);
    });
  });

  group('size', () {
    final files = [
      t('small', size: 500 * 1000),
      t('mid', size: 100 * 1000 * 1000),
      t('big', size: 2 * 1000 * 1000 * 1000),
      t('unknown'),
    ];
    test('SI units K/M/G/T, optional B, case-insensitive', () {
      expect(hits('size>100M', files), ['big']);
      expect(hits('size>=100M', files), ['mid', 'big']);
      expect(hits('size<1m', files), ['small']);
      expect(hits('size<=500KB', files), ['small']);
      expect(hits('size>1.5G', files), ['big']);
      expect(hits('size=100MB', files), ['mid']);
      expect(hits('size:500000', files), ['small']);
      expect(hits('size<1t', files), ['small', 'mid', 'big']);
    });
    test('binary KiB/MiB/GiB', () {
      expect(
        hits('size<1MiB', [t('a', size: 1048575), t('b', size: 1048576)]),
        ['a'],
      );
    });
    test('unknown size never matches a comparison', () {
      expect(hits('size<1G', files), ['small', 'mid']);
      expect(hits('-size>1M', files), ['small', 'unknown']);
    });
  });

  group('duration', () {
    final files = [
      t('short', dur: 90),
      t('song', dur: 240),
      t('long', dur: 5400),
      t('none'),
    ];
    test('s / m / h, compounds and clock form', () {
      expect(hits('dur<2m', files), ['short']);
      expect(hits('dur>=4m', files), ['song', 'long']);
      expect(hits('dur>1h', files), ['long']);
      expect(hits('dur=1h30m', files), ['long']);
      expect(hits('dur<=90s', files), ['short']);
      expect(hits('duration>1:30', files), ['song', 'long']);
      expect(hits('len<1:00:00', files), ['short', 'song']);
      expect(hits('dur>2.5m', files), ['song', 'long']);
      expect(hits('dur<10min', files), ['short', 'song']);
    });
  });

  group('added', () {
    final files = [
      t('today', added: now.subtract(const Duration(hours: 2))),
      t('lastweek', added: now.subtract(const Duration(days: 5))),
      t('old', added: now.subtract(const Duration(days: 60))),
      t('ancient', added: now.subtract(const Duration(days: 800))),
      t('undated'),
    ];
    test('age: < newer than, > older than (h d w mo y)', () {
      expect(hits('added<7d', files), ['today', 'lastweek']);
      expect(hits('added>7d', files), ['old', 'ancient']);
      expect(hits('added<1w', files), ['today', 'lastweek']);
      expect(hits('added<3h', files), ['today']);
      expect(hits('added>1mo', files), ['old', 'ancient']);
      expect(hits('added>=2y', files), ['ancient']);
      expect(hits('age<1d', files), ['today']);
    });
    test('date: compares whole days (or months)', () {
      expect(hits('added>2026-10-14', files), ['today', 'lastweek']);
      expect(hits('added>=2026-10-15', files), ['today', 'lastweek']);
      expect(hits('added<2026-10-15', files), ['old', 'ancient']);
      expect(hits('added=2026-10-20', files), ['today']);
      expect(hits('added:2026-10', files), ['today', 'lastweek']);
      expect(hits('added<=2026-08', files), ['old', 'ancient']);
    });
  });

  group('src / is', () {
    final files = [
      t('m', album: 'LP'),
      t('v'),
      t('p', source: TrackSource.rss),
      t('l', source: TrackSource.local),
      t('d', dub: true),
    ];
    test('kind names and aliases', () {
      expect(hits('src:rss', files), ['p']);
      expect(hits('src:podcast', files), ['p']);
      expect(hits('src:ytm', files), ['m']);
      expect(hits('kind:music', files), ['m']);
      expect(hits('src:yt', files), ['v', 'd']);
      expect(hits('source:youtube', files), ['v', 'd']);
      expect(hits('type:local', files), ['l']);
      expect(hits('-src:rss -src:local', files), ['m', 'v', 'd']);
    });
    test('is:dub and is:<kind>', () {
      expect(hits('is:dub', files), ['d']);
      expect(hits('is:podcast', files), ['p']);
    });
  });

  test('terms combine with AND', () {
    final files = [
      t('a', size: 200 * 1000 * 1000, source: TrackSource.rss, dur: 300),
      t('b', size: 200 * 1000 * 1000, source: TrackSource.rss, dur: 3000),
      t('c', size: 200 * 1000 * 1000, dur: 300),
    ];
    expect(hits('size>100M src:rss dur<10m', files), ['a']);
  });

  group('errors are collected, valid terms still apply', () {
    final files = [t('a', size: 10), t('b', size: 2000)];
    void bad(String text, String fragment) {
      final query = q(text);
      expect(query.errors, hasLength(1), reason: text);
      expect(query.errors.single, contains(fragment), reason: text);
    }

    test('messages', () {
      bad('size>abc', 'size');
      bad('size>', 'size');
      bad('dur<10', 'unit');
      bad('added<10m', 'mo');
      bad('added<soon', 'added');
      bad('added:7d', 'added');
      bad('src:vinyl', 'vinyl');
      bad('is:shiny', 'shiny');
      bad('foo:bar', 'foo');
      bad('title>x', 'title');
      bad('artist:"unclosed', 'quote');
      bad('added>2026-13-01', 'added');
    });
    test('the valid rest of the query still filters', () {
      final query = q('size>1K foo:bar');
      expect(query.errors, hasLength(1));
      expect(files.where(query.matches).map((f) => f.title), ['b']);
    });
  });

  test('never throws on random input (seeded fuzz)', () {
    final rng = Random(42);
    const alphabet =
        'abcdefghijklmnopqrstuvwxyz0123456789 :<>=-"\'.:/'
        'KMGTsmhdwoy';
    final files = [
      t('x', size: 1, dur: 1, added: now, album: 'y'),
      t('z', source: TrackSource.rss),
    ];
    for (var i = 0; i < 2000; i++) {
      final len = rng.nextInt(24);
      final text = String.fromCharCodes([
        for (var j = 0; j < len; j++)
          alphabet.codeUnitAt(rng.nextInt(alphabet.length)),
      ]);
      expect(files.where(q(text).matches).length, lessThan(3));
    }
  });
}
