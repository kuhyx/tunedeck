/// The browser half of the public build: storage, the file picker, the player.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:tunedeck/app/queue_store.dart';
import 'package:tunedeck/site/blob_store.dart';
import 'package:tunedeck/site/library.dart';
import 'package:tunedeck/site/site_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/tunedeck_player.dart';
import 'package:web/web.dart' as web;

// The sandbox script prefixes database names with `app:tunedeck:`.
const _database = 'tunedeck';
const _stateStore = 'state';
const _stateKey = 'library';

/// Builds the app on this browser's own storage.
Future<Widget> startSite() async {
  final storage = await BrowserStorage.open();
  final library = await SiteLibrary.open(storage);
  final backend = JsonBackend(library);
  final queue = BackendQueueStore(backend);
  final player = await initPlayer(
    backend,
    localUrlFor: (t) => Uri.parse(storage.urlOf(t.path) ?? ''),
    youtubeAvailable: false,
    store: queue,
  );
  await restoreSavedQueue(player, backend, queue, youtube: false);
  return SiteApp(
    library: library,
    backend: backend,
    player: player,
    pickFiles: pickBrowserFiles,
    // Phones have no folder picker; a mouse is the sign of a computer.
    canPickFolder: web.window.matchMedia('(pointer: fine)').matches,
  );
}

/// The state text and the audio files, each in its own IndexedDB database.
class BrowserStorage implements SiteStorage {
  new _(this._files, this._stateDb, this._state);

  /// Opens both databases and reads the saved state.
  static Future<BrowserStorage> open({String database = _database}) async {
    final files = await BlobStore.open(
      idbFactoryBrowser,
      database: database,
      makeUrl: (bytes, mimeType) => web.URL.createObjectURL(
        web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType)),
      ),
      // A JS interop member cannot be torn off.
      // ignore: unnecessary_lambdas
      revokeUrl: (url) => web.URL.revokeObjectURL(url),
    );
    final stateDb = await idbFactoryBrowser.open(
      '$database.state',
      version: 1,
      onUpgradeNeeded: (event) => event.database.createObjectStore(_stateStore),
    );
    final txn = stateDb.transaction(_stateStore, idbModeReadOnly);
    final saved = await txn.objectStore(_stateStore).getObject(_stateKey);
    await txn.completed;
    return BrowserStorage._(files, stateDb, saved as String?);
  }

  final BlobStore _files;
  final Database _stateDb;

  // Held in memory so [readState] can answer at once.
  String? _state;

  @override
  String? readState() => _state;

  @override
  void writeState(String state) {
    _state = state;
    final txn = _stateDb.transaction(_stateStore, idbModeReadWrite);
    unawaited(txn.objectStore(_stateStore).put(state, _stateKey));
  }

  @override
  Future<void> putFile(String key, Uint8List bytes) => _files.put(key, bytes);

  @override
  Future<void> deleteFiles(Iterable<String> keys) => _files.delete(keys);

  @override
  String? urlOf(String key) => _files.urlOf(key);

  @override
  int? sizeOf(String key) => _files.sizeOf(key);
}

/// Asks the visitor for files, or a whole folder; empty when cancelled.
Future<List<PickedFile>> pickBrowserFiles({required bool folder}) {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..multiple = true;
  if (folder) {
    input.setAttribute('webkitdirectory', '');
  } else {
    input.accept = 'audio/*,.flac,.opus,.lrc,.txt';
  }
  final done = Completer<List<PickedFile>>();
  void finish() {
    if (done.isCompleted) return;
    final files = input.files;
    done.complete([
      if (files != null)
        for (var i = 0; i < files.length; i++) _picked(files.item(i)!),
    ]);
    input.remove();
  }

  input
    ..onchange = ((web.Event _) => finish()).toJS
    ..addEventListener('cancel', ((web.Event _) => finish()).toJS)
    ..style.display = 'none';
  // In the page, so a browser does not drop it before it answers.
  web.document.body!.append(input);
  input.click();
  return done.future;
}

PickedFile _picked(web.File file) => (
  name: file.name,
  read: () async => (await file.arrayBuffer().toDart).toDart.asUint8List(),
  seconds: () => _seconds(file),
);

/// The length the browser reads from the file; null when it cannot.
Future<int?> _seconds(web.File file) async {
  final url = web.URL.createObjectURL(file);
  final audio = web.HTMLAudioElement()..preload = 'metadata';
  final done = Completer<int?>();
  void finish(int? seconds) {
    if (!done.isCompleted) done.complete(seconds);
  }

  audio
    ..onloadedmetadata = ((web.Event _) {
      final length = audio.duration;
      finish(length.isFinite ? length.round() : null);
    }).toJS
    ..onerror = ((web.Event _) => finish(null)).toJS
    ..src = url;
  final seconds = await done.future.timeout(
    const Duration(seconds: 5),
    onTimeout: () => null,
  );
  web.URL.revokeObjectURL(url);
  return seconds;
}
