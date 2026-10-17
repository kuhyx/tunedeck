import 'package:test/test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

const fakeOtherArtist = 'UC-fake-other';

void main() {
  test('FakeBackend: artist page, sections, channel pages, searches', () async {
    final b = FakeBackend();
    final page = await b.artist(FakeBackend.artistId);
    expect(page.name, 'Fake Artist');
    final keys = [for (final s in page.sections) s.key];
    expect(keys, ArtistSectionKey.values);
    final collabs = page.sections.last;
    expect((collabs.items.length, collabs.more), (0, true));
    final songs = await b.artistSection(FakeBackend.artistId, .songs);
    expect(songs.items.length, greaterThan(page.sections.first.items.length));
    expect((await b.artistSection(FakeBackend.artistId, .collabs)).items, [
      isA<Track>().having((t) => t.artistLinks.length, 'links', 2),
    ]);
    expect(
      (await b.artistSection(FakeBackend.artistId, .related)).collections,
      everyElement(
        isA<Collection>().having((c) => c.kind, 'kind', CollectionKind.artist),
      ),
    );
    await expectLater(b.artist('nope'), throwsA(isA<BackendException>()));
    final other = await b.artistSection(fakeOtherArtist, .songs);
    expect(other.items, hasLength(5));
    final artists = await b.searchCollections('Fake', .artists);
    expect(artists.single.kind, CollectionKind.artist);

    final first = await b.channel(FakeBackend.channelId, .videos);
    expect(first.nextPage, 1);
    final second = await b.channel(FakeBackend.channelId, .videos, page: 1);
    expect(second.nextPage, isNull);
    final ids = {
      for (final t in [...first.items, ...second.items]) t.videoId,
    };
    expect(ids, hasLength(first.items.length + second.items.length));
    final live = await b.channel(FakeBackend.channelId, .live);
    expect(live.items.first.live, isTrue);
    final lists = await b.channel(FakeBackend.channelId, .playlists);
    expect(lists.collections.single.kind, CollectionKind.ytPlaylist);
    await expectLater(
      b.channel('nope', .videos),
      throwsA(isA<BackendException>()),
    );

    final videos = await b.searchYoutube('Fake');
    expect(videos.items, hasLength(5));
    expect(videos.items.every((t) => t.channelId != null), isTrue);
    final chans = await b.searchYoutube('Fake', filter: .channels);
    expect(chans.collections.single.kind, CollectionKind.channel);
    final pls = await b.searchYoutube('Fake', filter: .playlists);
    expect(pls.collections.single.kind, CollectionKind.ytPlaylist);
    final (title, items) = await b.browse(
      pls.collections.single.browseId,
      .ytPlaylist,
    );
    expect((title, items.length), (pls.collections.single.title, 5));
    // Every fake row the new screens show can actually be played.
    for (final t in [...songs.items, ...first.items, ...live.items]) {
      expect((await b.extractAudio(t.videoId)).url, isNotEmpty);
    }
  });
}
