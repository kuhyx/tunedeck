/// The screens of the public browser build: files and playlists, with the
/// app's own downloads grid and player.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:design_system/design_system.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck/site/library.dart';
import 'package:tunedeck/site/lyrics_sheet.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/tunedeck_local.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

/// One file the visitor picked.
typedef PickedFile = ({
  String name,
  Future<Uint8List> Function() read,
  Future<int?> Function() seconds,
});

/// Asks for files (or a folder).
typedef PickFiles = Future<List<PickedFile>> Function({required bool folder});

const _lyricsExtensions = {'lrc', 'txt'};

String _extension(String name) => name.split('.').last.toLowerCase();

/// The root widget.
class SiteApp extends StatelessWidget {
  /// Creates the app over its services.
  const new({
    required this.library,
    required this.backend,
    required this.player,
    required this.pickFiles,
    this.canPickFolder = false,
    super.key,
  });

  /// The visitor's library.
  final SiteLibrary library;

  /// [library] as the screens see it.
  final Backend backend;

  /// The player.
  final PlayerController player;

  /// The file picker.
  final PickFiles pickFiles;

  /// Whether this browser can pick a folder.
  final bool canPickFolder;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'tunedeck',
    debugShowCheckedModeBanner: false,
    theme: buildDarkTheme(),
    home: _Home(app: this),
  );
}

class _Home extends StatefulWidget {
  const new({required this.app});

  final SiteApp app;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  late final _downloads = DownloadsController(widget.app.backend);
  var _tab = 0;
  var _revision = 0;
  var _adding = false;

  SiteLibrary get _library => widget.app.library;
  PlayerController get _player => widget.app.player;

  @override
  void dispose() {
    _downloads.dispose();
    super.dispose();
  }

  void _play(List<LocalTrack> queue, int index) => unawaited(
    _player.playItems([for (final t in queue) LocalItem(t)], start: index),
  );

  // From the end, so the song after a deleted current one is a kept one.
  Future<void> _dropFromQueue(List<LocalTrack> gone) async {
    final paths = {for (final t in gone) t.path};
    for (var i = _player.items.length - 1; i >= 0; i--) {
      if (_player.items[_player.playOrder[i]] case LocalItem(:final track)
          when paths.contains(track.path)) {
        await _player.removeAt(i);
      }
    }
  }

  void _say(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _add({required bool folder}) async {
    final picked = await widget.app.pickFiles(folder: folder);
    if (picked.isEmpty || !mounted) return;
    setState(() => _adding = true);
    var added = 0;
    var full = false;
    final lyrics = <PickedFile>[];
    for (final file in picked) {
      final extension = _extension(file.name);
      if (_lyricsExtensions.contains(extension)) lyrics.add(file);
      if (!audioExtensions.contains(extension)) continue;
      try {
        final seconds = await file.seconds();
        await _library.addFile(file.name, await file.read(), seconds: seconds);
        added++;
      } on Object {
        full = true;
        break;
      }
    }
    // After the audio, so lyrics picked with their songs find them.
    var matched = 0;
    for (final file in lyrics) {
      final text = utf8.decode(await file.read(), allowMalformed: true);
      if (_library.matchLyrics(file.name, text)) matched++;
    }
    if (!mounted) return;
    setState(() {
      _adding = false;
      _revision++;
    });
    if (full) {
      _say('This browser has no room for more files');
    } else if (added == 0 && matched == 0) {
      _say('No audio files there');
    }
  }

  Widget _files() => DownloadsScreen(
    key: ValueKey(_revision),
    backend: widget.app.backend,
    downloads: _downloads,
    onPlayLocal: _play,
    onDeleted: (gone) => unawaited(_dropFromQueue(gone)),
    // Every file here is the visitor's own: nothing to filter by source.
    kindChips: const [],
    extraActions: [
      if (_adding)
        const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: SizedBox.square(
            dimension: AppSpacing.lg,
            child: CircularProgressIndicator(semanticsLabel: 'Adding files'),
          ),
        ),
      IconButton(
        tooltip: 'Add files',
        icon: const Icon(Icons.add, semanticLabel: 'Add audio files'),
        onPressed: _adding ? null : () => unawaited(_add(folder: false)),
      ),
      if (widget.app.canPickFolder)
        IconButton(
          tooltip: 'Add folder',
          icon: const Icon(
            Icons.create_new_folder_outlined,
            semanticLabel: 'Add a folder',
          ),
          onPressed: _adding ? null : () => unawaited(_add(folder: true)),
        ),
    ],
  );

  Widget _playlists() => Scaffold(
    body: SafeArea(
      child: ListView(
        children: [
          for (final list in _library.playlists)
            ListTile(
              leading: const Icon(Icons.queue_music),
              title: Text(list.name),
              subtitle: Text('${_library.tracksOf(list).length}'),
              onTap: () {
                final tracks = _library.tracksOf(list);
                if (tracks.isNotEmpty) _play(tracks, 0);
              },
              trailing: IconButton(
                tooltip: 'Delete playlist',
                icon: Icon(
                  Icons.delete_outline,
                  semanticLabel: 'Delete playlist ${list.name}',
                ),
                onPressed: () =>
                    setState(() => _library.deletePlaylist(list.name)),
              ),
            ),
          const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: KuhyCredit(alignStart: true),
          ),
        ],
      ),
    ),
  );

  Future<void> _saveQueue(BuildContext context) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _NameDialog(),
    );
    if (name == null || name.isEmpty) return;
    setState(
      () => _library.savePlaylist(name, [
        for (final item in _player.items)
          if (item is LocalItem) item.track.path,
      ]),
    );
  }

  void _openPlayer() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => NowPlayingScreen(
        controller: _player,
        onSaveQueue: (context) => unawaited(_saveQueue(context)),
        extraActions: [LyricsButton(app: widget.app)],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: _tab == 0 ? _files() : _playlists(),
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MiniPlayer(controller: _player, onOpen: _openPlayer),
        NavigationBar(
          selectedIndex: _tab,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.library_music, semanticLabel: 'Files'),
              label: 'Files',
            ),
            NavigationDestination(
              icon: Icon(Icons.queue_music, semanticLabel: 'Playlists'),
              label: 'Playlists',
            ),
          ],
        ),
      ],
    ),
  );
}

class _NameDialog extends StatefulWidget {
  const new();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop(_name.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    content: TextField(
      controller: _name,
      autofocus: true,
      decoration: const InputDecoration(hintText: 'Playlist name'),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      IconButton(
        tooltip: 'Cancel',
        icon: const Icon(Icons.close, semanticLabel: 'Cancel'),
        onPressed: () => Navigator.of(context).pop(),
      ),
      IconButton(
        tooltip: 'Save',
        icon: const Icon(Icons.check, semanticLabel: 'Save playlist'),
        onPressed: _done,
      ),
    ],
  );
}
