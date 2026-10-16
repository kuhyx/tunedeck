/// Search: YouTube Music catalogue tab and all-of-YouTube (audio-only) tab.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/async_loader.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/collection_screen.dart';
import 'package:tunedeck_library/src/error_views.dart';
import 'package:tunedeck_library/src/track_tile.dart';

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
      return _prompt();
    }
    return AsyncLoader<List<Track>>(
      key: ValueKey(key),
      load: load,
      onLogin: widget.onLogin,
      isEmpty: (t) => t.isEmpty,
      emptyIcon: Icons.search_off,
      emptyTitle: 'No results',
      emptyMessage: 'Nothing found for "$_query".',
      builder: (_, tracks, _, _) => TrackListView(
        backend: widget.backend,
        tracks: tracks,
        onPlayTracks: widget.onPlayTracks,
        onLogin: widget.onLogin,
      ),
    );
  }

  Widget _collections() {
    if (_query.isEmpty) {
      return _prompt();
    }
    return AsyncLoader<List<Collection>>(
      key: ValueKey(('collections', _query, _filter)),
      load: () => widget.backend.searchCollections(_query, _filter),
      onLogin: widget.onLogin,
      isEmpty: (c) => c.isEmpty,
      emptyIcon: Icons.search_off,
      emptyTitle: 'No results',
      emptyMessage: 'Nothing found for "$_query".',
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

  Widget _prompt() => const EmptyState(
    icon: Icons.search,
    title: 'Search',
    message: 'Type a song, artist or video to start.',
  );

  Widget _musicTab() => Column(
    children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            for (final f in MusicFilter.values)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: ChoiceChip(
                  label: Text(f.name[0].toUpperCase() + f.name.substring(1)),
                  selected: f == _filter,
                  onSelected: (_) => setState(() => _filter = f),
                ),
              ),
          ],
        ),
      ),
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
      return Scaffold(
        appBar: AppBar(title: const Text('Search')),
        body: const YoutubeUnavailableView(),
      );
    }
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Search',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: _onChanged,
            onSubmitted: _commit,
          ),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Music'),
              Tab(text: 'YouTube'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _KeepAlive(child: _musicTab()),
            _KeepAlive(
              child: _results(() => widget.backend.searchYoutube(_query), (
                'youtube',
                _query,
              )),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keeps an offscreen tab's state so switching tabs does not re-search.
class _KeepAlive extends StatefulWidget {
  const new({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
