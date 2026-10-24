import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';

LocalTrack t(
  String title, {
  String? album,
  TrackSource source = TrackSource.youtube,
}) => LocalTrack(path: '/m/$title', title: title, album: album, source: source);

void main() {
  group('kindOf', () {
    test('rss is a podcast, local stays local', () {
      expect(kindOf(t('a', source: TrackSource.rss)), DownloadKind.podcast);
      expect(kindOf(t('a', source: TrackSource.local)), DownloadKind.local);
    });
    test('a YouTube download with album metadata is YT Music', () {
      expect(kindOf(t('a', album: 'LP')), DownloadKind.ytMusic);
      expect(kindOf(t('a')), DownloadKind.youtube);
      expect(kindOf(t('a', album: '')), DownloadKind.youtube);
    });
    test('labels', () {
      expect(DownloadKind.values.map((k) => k.label), [
        'YT Music',
        'YouTube',
        'Podcast',
        'Local',
      ]);
    });
  });

  group('formatBytes (SI, like the size> units)', () {
    test('steps', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(999), '999 B');
      expect(formatBytes(1000), '1.0 KB');
      expect(formatBytes(1500000), '1.5 MB');
      expect(formatBytes(123456789), '123 MB');
      expect(formatBytes(12345678), '12.3 MB');
      expect(formatBytes(2000000000), '2.0 GB');
      expect(formatBytes(3 * 1000 * 1000 * 1000 * 1000), '3.0 TB');
    });
  });

  test('parsers reject what they cannot read', () {
    expect(parseSize('1Mi'), 1048576);
    expect(parseSize('1iB'), isNull);
    expect(parseSize('1.5GiB'), 1610612736);
    expect(parseDuration('10'), isNull);
    expect(parseDuration('1:99'), isNull);
    expect(parseDuration('3:20'), 200);
    expect(parseAge('10m'), isNull);
    expect(parseAge('1y2w'), const Duration(days: 379));
    expect(parseDateSpan('2026-02-30', DateTime.utc(2026)), isNull);
    expect(
      parseDateSpan('2026-12', DateTime.utc(2026))!.$2,
      DateTime.utc(2027),
    );
  });
}
