import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:tunedeck/site/blob_store.dart';
import 'package:tunedeck/site/library.dart';
import 'package:tunedeck/site/lrc.dart';
import 'package:tunedeck/site/samples.dart';
import 'package:tunedeck/site/tags.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

import 'memory_storage.dart';

/// An ID3v2.3 header with one UTF-8 title frame.
Uint8List tagged(String title) {
  final text = utf8.encode(title);
  return Uint8List.fromList([
    ...'ID3'.codeUnits, 3, 0, 0, 0, 0, 0, text.length + 11, //
    ...'TIT2'.codeUnits, 0, 0, 0, text.length + 1, 0, 0, 3, ...text,
  ]);
}

void main() {
  test('a first visit has the samples, and a reload keeps them', () async {
    final storage = MemoryStorage();
    final first = await SiteLibrary.open(storage);
    expect(first.tracks, hasLength(samples.length));
    expect(first.playlists.single.paths, hasLength(samples.length));
    expect(first.lyricsOf(first.tracks.first.path), isNotNull);

    final again = await SiteLibrary.open(storage);
    expect(again.tracks, hasLength(samples.length));
  });

  test('add, match lyrics, save a playlist, delete', () async {
    final storage = MemoryStorage();
    final library = await SiteLibrary.open(storage);
    final backend = JsonBackend(library);

    expect(await library.addFile('notes.pdf', Uint8List(1)), isNull);
    final path = await library.addFile('Ana - Tide.mp3', Uint8List(7));
    expect(await library.addFile('Ana - Tide.mp3', Uint8List(7)), path);
    expect(await library.addFile('Ana - Tide.mp3', Uint8List(8)), isNot(path));
    final added = library.tracks.last;
    expect((added.title, added.artist), ('Tide', 'Ana'));
    expect(library.matchLyrics('ana - tide.lrc', 'la'), isTrue);
    expect(library.matchLyrics('other.lrc', 'la'), isFalse);
    library.savePlaylist('Mine', [path!]);
    expect(library.tracksOf(library.playlists.last), hasLength(1));

    final result = await backend.deleteLocal([path]);
    expect((result.deleted, result.freedBytes), (1, 7));
    expect(library.tracksOf(library.playlists.last), isEmpty);
    expect(storage.files, isNot(contains(path)));
    library.deletePlaylist('Mine');
    expect(library.playlists, hasLength(1));
  });

  test('answers the calls the app makes', () async {
    final backend = JsonBackend(await SiteLibrary.open(MemoryStorage()));
    expect((await backend.capabilities()).youtubeAvailable, isFalse);
    expect(await backend.downloadsList(), isNotEmpty);
    await backend.saveDownloadsView({'query': 'a'});
    expect(await backend.loadDownloadsView(), {'query': 'a'});
    await backend.saveQueue({'items': <Object?>[]});
    expect(await backend.loadQueue(), {'items': <Object?>[]});
    expect((await backend.settings()).autoDownload, isFalse);
  });

  test('tags win over the file name', () {
    expect(readTags('x - y.mp3', tagged('Real')).title, 'Real');
    expect(readTags('plain.mp3', Uint8List(3)).title, 'plain');
  });

  test('lyrics: timed lines follow the playhead, plain ones do not', () {
    final timed = parseLyrics('[ar:x]\n[00:02.0]two\n[00:00.0]one');
    expect([for (final l in timed) l.text], ['one', 'two']);
    expect(currentLine(timed, const Duration(seconds: 3)), 1);
    expect(parseLyrics('a\nb').map((l) => l.at), [null, null]);
  });

  test('a sample renders to a WAV of its length', () {
    final wav = renderWav(samples.first);
    expect(String.fromCharCodes(wav, 0, 4), 'RIFF');
    expect((wav.length - 44) ~/ 44100, samples.first.seconds);
  });

  test('a stored file survives a reopen, typed by its extension', () async {
    final factory = newIdbFactoryMemory();
    final revoked = <String>[];
    Future<BlobStore> open() => BlobStore.open(
      factory,
      database: 'files-test',
      makeUrl: (bytes, mime) => 'blob:$mime/${bytes.length}',
      revokeUrl: revoked.add,
    );
    await (await open()).put('audio/1.mp3', Uint8List(3));

    final again = await open();
    expect(again.urlOf('audio/1.mp3'), 'blob:audio/mpeg/3');
    expect(again.sizeOf('audio/1.mp3'), 3);
    await again.delete(['audio/1.mp3']);
    expect(again.urlOf('audio/1.mp3'), isNull);
    expect(revoked, ['blob:audio/mpeg/3']);
  });
}
