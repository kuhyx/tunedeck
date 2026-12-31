/// Search: YouTube Music catalogue tab and all-of-YouTube (audio-only) tab.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/collection_screen.dart';
import 'package:tunedeck_library/src/error_views.dart';
import 'package:tunedeck_library/src/search_arrange.dart';
import 'package:tunedeck_library/src/search_menus.dart';
import 'package:tunedeck_library/src/search_parts.dart';
import 'package:tunedeck_library/src/track_tile.dart';
import 'package:tunedeck_library/src/youtube_search_tab.dart';

/// Two-tab search with a debounced input field.
class SearchScreen extends StatefulWidget {
  /// Creates the screen; [debounce] is how long typing must pause.
  const new({
    required this.backend,
    required this.onPlayTracks,
    this.onLogin,
    this.debounce = const Duration(milliseconds: 400),
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Open the login screen.
  final VoidCallback? onLogin;

  /// Pause after the last keystroke before a search runs.
  final Duration debounce;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _timer;
  var _query = '';
  MusicFilter _filter = MusicFilter.songs;
  var _youtubeAvailable = true;
  var _local = const LocalView();

  @override
  void initState() {
    super.initState();
    unawaited(_checkCapabilities());
  }

  Future<void> _checkCapabilities() async {
    try {
      final caps = await widget.backend.capabilities();
      if (mounted && !caps.youtubeAvailable) {
        setState(() => _youtubeAvailable = false);
      }
    } on BackendException {
      // Unknown: let the searches themselves report the failure.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _commit(String text) {
    _timer?.cancel();
    final q = text.trim();
    if (q != _query) {
      setState(() => _query = q);
    }
  }

  void _onChanged(String text) {
    _timer?.cancel();
    _timer = Timer(widget.debounce, () => _commit(text));
  }

  Widget _results(Future<List<Track>> Function() load, Object key) {
    if (_query.isEmpty) {
      return const SearchPrompt();
    }
    return AsyncLoader<List<Track>>(
      key: ValueKey(key),
      load: load,
      onLogin: widget.onLogin,
      isEmpty: (t) => t.isEmpty,
      emptyIcon: Icons.search_off,
      emptySemantics: 'No results',
      builder: (_, tracks, _, _) {
        // Local only: YouTube Music search has no server-side sort.
        final shown = _local.apply(tracks);
        return shown.isEmpty
            ? const NoLocalMatch()
            : TrackListView(
                backend: widget.backend,
                tracks: shown,
                onPlayTracks: widget.onPlayTracks,
                onLogin: widget.onLogin,
              );
      },
    );
  }

  /// YouTube Music rows carry views and a length, no comments or dates.
  Widget _songOptions() => OptionRow(
    children: localMenus(
      _local,
      (v) => setState(() => _local = v),
      orders: const [.found, .views, .longest, .shortest],
      withLength: true,
    ),
  );

  Widget _collections() {
    if (_query.isEmpty) {
      return const SearchPrompt();
    }
    return AsyncLoader<List<Collection>>(
      key: ValueKey(('collections', _query, _filter)),
      load: () => widget.backend.searchCollections(_query, _filter),
      onLogin: widget.onLogin,
      isEmpty: (c) => c.isEmpty,
      emptyIcon: Icons.search_off,
      emptySemantics: 'No results',
      builder: (_, items, _, _) => ListView(
        children: [
          for (final c in items)
            CollectionTile(
              backend: widget.backend,
              collection: c,
              onPlayTracks: widget.onPlayTracks,
              onLogin: widget.onLogin,
            ),
        ],
      ),
    );
  }

  Widget _musicTab() => Column(
    children: [
      FilterChips(
        values: MusicFilter.values,
        selected: _filter,
        onSelected: (f) => setState(() => _filter = f),
      ),
      if (_filter == MusicFilter.songs && _query.isNotEmpty) _songOptions(),
      Expanded(
        child: _filter == MusicFilter.songs
            ? _results(() => widget.backend.searchMusic(_query, _filter), (
                'music',
                _query,
                _filter,
              ))
            : _collections(),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (!_youtubeAvailable) {
      return const AppPage(name: 'Search', body: YoutubeUnavailableView());
    }
    return DefaultTabController(
      length: 2,
      child: AppPage(
        name: 'Search',
        tabs: const TabBar(
          tabs: [
            // Icon-only tabs: the one-word tooltip names each source.
            Tab(
              icon: Tooltip(
                message: 'Music',
                child: Icon(Icons.music_note, semanticLabel: 'Music'),
              ),
            ),
            Tab(
              icon: Tooltip(
                message: 'YouTube',
                child: Icon(Icons.smart_display, semanticLabel: 'YouTube'),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: TextField(
                controller: _controller,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search, semanticLabel: 'Search'),
                ),
                onChanged: _onChanged,
                onSubmitted: _commit,
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  TabKeepAlive(child: _musicTab()),
                  TabKeepAlive(
                    child: YoutubeSearchTab(
                      backend: widget.backend,
                      query: _query,
                      onPlayTracks: widget.onPlayTracks,
                      onLogin: widget.onLogin,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
