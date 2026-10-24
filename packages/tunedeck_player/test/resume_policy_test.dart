import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/resume_policy.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

Duration m(int minutes) => Duration(minutes: minutes);

Track _track(int? seconds, {bool live = false}) => Track(
  videoId: 'v',
  title: 'T',
  artists: const [],
  durationS: seconds,
  live: live,
);

LocalItem _file(TrackSource source, {String? guid, String? videoId}) =>
    LocalItem(
      LocalTrack(
        path: '/m/a.m4a',
        title: 'A',
        source: source,
        guid: guid,
        videoId: videoId,
      ),
    );

void main() {
  test('a download shares the key of what it was downloaded from', () {
    expect(resumeKey(_file(TrackSource.rss, guid: 'g')), 'rss:g');
    expect(resumeKey(_file(TrackSource.youtube, videoId: 'v')), 'yt:v');
    expect(resumeKey(_file(TrackSource.local)), 'local:/m/a.m4a');
    expect(resumeKey(YoutubeItem(_track(60))), 'yt:v');
  });

  test('episodes and long or unknown-length items look up a position', () {
    expect(mayResume(_file(TrackSource.rss)), isTrue);
    expect(mayResume(YoutubeItem(_track(null))), isTrue);
    expect(mayResume(YoutubeItem(_track(21 * 60))), isTrue);
    expect(mayResume(YoutubeItem(_track(20 * 60))), isFalse);
    expect(mayResume(YoutubeItem(_track(null, live: true))), isFalse);
  });

  test('only episodes and items over 20 minutes keep one', () {
    final song = YoutubeItem(_track(null));
    expect(remembers(song, m(4)), isFalse);
    expect(remembers(song, null), isFalse);
    expect(remembers(song, m(21)), isTrue);
    expect(remembers(_file(TrackSource.rss), null), isTrue);
    expect(remembers(_file(TrackSource.local), m(30)), isTrue);
  });

  test('finished = past 95 % or under 30 s left; unknown length never', () {
    expect(finished(m(56), m(60)), isFalse);
    expect(finished(m(57), m(60)), isTrue);
    expect(finished(const Duration(seconds: 90), m(2)), isFalse);
    expect(finished(const Duration(seconds: 91), m(2)), isTrue);
    expect(finished(m(500), null), isFalse);
  });
}
