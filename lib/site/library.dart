import 'dart:convert';
import 'dart:typed_data';

import 'package:tunedeck/site/samples.dart';
import 'package:tunedeck/site/tags.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Where the library lives: one small state text and the audio files.
abstract interface class SiteStorage {
  /// The saved state; null on a first visit.
  String? readState();

  /// Replaces the saved state.
  void writeState(String state);

  /// Stores one audio file.
  Future<void> putFile(String key, Uint8List bytes);

  /// Deletes audio files.
  Future<void> deleteFiles(Iterable<String> keys);

  /// Playable URL of a stored file.
  String? urlOf(String key);

  /// Size of a stored file.
  int? sizeOf(String key);
}

/// A named list of library paths.
typedef SitePlaylist = ({String name, List<String> paths});

/// Extensions a picked file must have to enter the library.
const audioExtensions = {
  'mp3', 'm4a', 'm4b', 'aac', 'ogg', 'oga', 'opus', 'wav', 'flac', 'webm', //
};

/// The core of the browser build: the app's [Transport] answered from
/// [SiteStorage], plus playlists and lyrics.
class SiteLibrary implements Transport {
  new _(this._storage, this._state);

  /// Loads the library, adding the sample tunes on a first visit.
  static Future<SiteLibrary> open(SiteStorage storage) async {
    final saved = storage.readState();
    final library = SiteLibrary._(
      storage,
      saved == null ? <String, Object?>{} : jsonDecode(saved) as Json,
    );
    if (saved == null) await library._seed();
    return library;
  }

  final SiteStorage _storage;
  final Json _state;

  late final Json _tracks = _map('tracks');
  late final Json _lyrics = _map('lyrics');
  late final Json _playlists = _map('playlists');
  late final Json _positions = _map('positions');

  Json _map(String key) =>
      _state.putIfAbsent(key, () => <String, Object?>{})! as Json;

  void _save() => _storage.writeState(jsonEncode(_state));

  Future<void> _seed() async {
    final paths = <String>[];
    for (final sample in samples) {
      final path = await addFile(
        '${sample.title}.wav',
        renderWav(sample),
        seconds: sample.seconds,
        artist: 'tunedeck samples',
      );
      paths.add(path!);
      if (sample.lyrics case final text?) _lyrics[path] = text;
    }
    _playlists['Samples'] = paths;
    _save();
  }

  /// Every file, as the core would list it.
  List<LocalTrack> get tracks => LocalTrack.listFrom(_tracks.values.toList());

  /// Stores an audio file once; null when [name] is not one.
  Future<String?> addFile(
    String name,
    Uint8List bytes, {
    int? seconds,
    String? artist,
  }) async {
    final extension = name.split('.').last.toLowerCase();
    if (!audioExtensions.contains(extension)) return null;
    // Picking a folder again must not list its songs twice.
    for (final MapEntry(key: path, value: track) in _tracks.entries) {
      if ((track! as Map)['file'] == name &&
          _storage.sizeOf(path) == bytes.length) {
        return path;
      }
    }
    final next = (_state['next'] as int? ?? 0) + 1;
    _state['next'] = next;
    final path = 'audio/$next.$extension';
    await _storage.putFile(path, bytes);
    final tags = readTags(name, bytes);
    _tracks[path] = <String, Object?>{
      'path': path,
      'file': name,
      'title': tags.title,
      'artist': tags.artist ?? artist,
      'album': tags.album,
      'duration_s': seconds,
      'source': TrackSource.local.name,
      'added_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'size_bytes': bytes.length,
    };
    _save();
    return path;
  }

  /// The lyrics of a file.
  String? lyricsOf(String path) => _lyrics[path] as String?;

  /// Sets the lyrics of a file.
  void setLyrics(String path, String text) {
    _lyrics[path] = text;
    _save();
  }

  /// Gives [text] to the track whose file name (without extension) or title
  /// matches [name]; false when none does.
  bool matchLyrics(String name, String text) {
    final stem = _stem(name);
    for (final MapEntry(:key, :value) in _tracks.entries) {
      final track = value! as Json;
      final title = (track['title']! as String).toLowerCase();
      if (_stem(track['file']! as String) == stem || title == stem) {
        setLyrics(key, text);
        return true;
      }
    }
    return false;
  }

  static String _stem(String name) {
    final dot = name.lastIndexOf('.');
    return (dot > 0 ? name.substring(0, dot) : name).toLowerCase();
  }

  /// Saved playlists, without files that are gone.
  List<SitePlaylist> get playlists => [
    for (final MapEntry(:key, :value) in _playlists.entries)
      (name: key, paths: (value! as List).cast<String>()),
  ];

  /// The files of [playlist], in its order.
  List<LocalTrack> tracksOf(SitePlaylist playlist) {
    final all = {for (final t in tracks) t.path: t};
    return [for (final p in playlist.paths) ?all[p]];
  }

  /// Saves [paths] as [name], replacing a playlist of that name.
  void savePlaylist(String name, List<String> paths) {
    _playlists[name] = paths;
    _save();
  }

  /// Removes a playlist; its files stay.
  void deletePlaylist(String name) {
    _playlists.remove(name);
    _save();
  }

  Future<Json> _delete(List<String> paths) async {
    final gone = paths.where(_tracks.containsKey).toList();
    var freed = 0;
    for (final path in gone) {
      freed += _storage.sizeOf(path) ?? 0;
    }
    await _storage.deleteFiles(gone);
    for (final path in gone) {
      _tracks.remove(path);
      _lyrics.remove(path);
      for (final list in _playlists.values) {
        (list! as List).remove(path);
      }
    }
    _save();
    return {'deleted': gone.length, 'freed_bytes': freed};
  }

  @override
  Future<Json> call(String method, Json params) async {
    switch (method) {
      case 'capabilities':
        return {'youtube_available': false};
      case 'ytdlp_version':
        return {'version': null};
      case 'downloads_list':
        return {'items': _tracks.values.toList()};
      case 'delete_local':
        return await _delete((params['paths']! as List).cast<String>());
      case 'downloads_view_get':
        return {'view': _state['view']};
      case 'downloads_view_set':
        _state['view'] = params['view'];
      case 'queue_get':
        return {'snapshot': _state['queue']};
      case 'queue_set':
        _state['queue'] = params['snapshot'];
      case 'position_get':
        return {'position_ms': _positions[params['key']]};
      case 'position_set':
        final key = params['key']! as String;
        if (params['position_ms'] case final int ms) {
          _positions[key] = ms;
        } else {
          _positions.remove(key);
        }
      case 'settings_get' || 'settings_set':
        return {
          'auto_download': false,
          'sponsorblock': false,
          'sponsor_categories': <String, Object?>{},
        };
      default:
        return {
          'error': {'code': 'bad_params', 'message': 'Not in the browser'},
        };
    }
    _save();
    return {};
  }
}
