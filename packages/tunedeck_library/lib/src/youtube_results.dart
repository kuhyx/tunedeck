/// One all-of-YouTube search, paged on scroll; video rows on screen get their
/// `video_details` (comments, exact date) in the background, a few at a time.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/details_queue.dart';
import 'package:tunedeck_library/src/error_views.dart';
import 'package:tunedeck_library/src/listing_view.dart';
import 'package:tunedeck_library/src/paging_footer.dart';
import 'package:tunedeck_library/src/scroll_anchor.dart';
import 'package:tunedeck_library/src/search_arrange.dart';
import 'package:tunedeck_library/src/search_menus.dart';
import 'package:tunedeck_library/src/shown_track.dart';
import 'package:tunedeck_library/src/youtube_query.dart';

/// Start the next page when less than this much list is left below.
const double _prefetchPx = 600;

/// Pages of `backend.searchYoutube` for [search], shown through [local].
class YoutubeResults extends StatefulWidget {
  /// Creates the list; key it by [YoutubeQuery.key].
  const new({
    required this.backend,
    required this.search,
    required this.onPlayTracks,
    this.local = const LocalView(),
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// What to search.
  final YoutubeQuery search;

  /// Local order and minimums over the loaded rows (no reload).
  final LocalView local;

  /// Start playback (queue = the rows shown).
  final PlayTracks onPlayTracks;

  /// Open the login screen.
  final VoidCallback? onLogin;

  @override
  State<YoutubeResults> createState() => _YoutubeResultsState();
}

class _YoutubeResultsState extends State<YoutubeResults> {
  final _scroll = ScrollController();
  final _items = <Track>[];
  final _seen = <String>{};
  final _collections = <Collection>[];
  final _details = <String, VideoDetails>{};
  late final _queue = DetailsQueue(
    fetch: widget.backend.videoDetails,
    onDetails: (id, d) => _rearrange(() => _details[id] = d),
  );
  int? _next = 0;
  var _busy = false;
  Object? _error;
  StackTrace? _stack;

  /// The row the list grows around ([ListingView.anchor]); null: the top.
  String? _anchorId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(YoutubeResults old) {
    super.didUpdateWidget(old);
    // A new local order or minimum keeps the anchor row in place; once it is
    // filtered out the list starts over at the top.
    final id = _anchorId;
    if (id != null && !_rows().any((t) => t.videoId == id)) {
      _anchorId = null;
      if (_scroll.hasClients) {
        _scroll.position.correctBy(-_scroll.position.pixels);
      }
    }
  }

  @override
  void dispose() {
    _queue.close();
    _scroll.dispose();
    super.dispose();
  }

  /// The loaded rows in the order shown. Paging (auto-fill, "Load more")
  /// keys off the user's own view; the server sort only adds an order over
  /// everything loaded so far.
  List<Track> _rows() => widget.local.under(widget.search.sort).apply([
    for (final t in _items)
      if (_details[t.videoId] case final d?) t.withDetails(d) else t,
  ]);

  /// Applies [change] to the loaded rows (a page, details) without moving
  /// the row being read; see [rebaseAnchor].
  void _rearrange(VoidCallback change) {
    final fromTop = rowsFromTop(_scroll);
    setState(change);
    _anchorId = rebaseAnchor(_scroll, fromTop, {
      for (final t in _rows()) t.videoId,
    }, _anchorId);
  }

  Future<void> _load() async {
    final page = _next;
    if (page == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final s = widget.search;
    try {
      final l = await widget.backend.searchYoutube(
        s.query,
        filter: s.filter,
        page: page,
        sort: s.sort,
        uploaded: s.uploaded,
        duration: s.duration,
      );
      if (!mounted) return;
      // Page n re-walks the earlier pages: rows may repeat.
      final fresh = [
        for (final t in l.items)
          if (_seen.add(t.videoId)) t,
      ];
      _rearrange(() {
        _items.addAll(fresh);
        _collections.addAll(l.collections);
        _next = l.nextPage;
        _busy = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _fillViewport());
    } on Object catch (e, s) {
      if (mounted) {
        setState(() {
          _error = e;
          _stack = s;
          _busy = false;
        });
      }
    }
  }

  void _wantDetails(String id) {
    if (widget.search.filter == YoutubeFilter.videos) _queue.want(id);
  }

  void _fillViewport() {
    // A page too short to scroll never sends a scroll notification. With a
    // local minimum set, more pages load only on scroll or "Load more".
    if (mounted &&
        widget.local.isPlain &&
        _scroll.hasClients &&
        _scroll.position.maxScrollExtent == 0) {
      unawaited(_load());
    }
  }

  bool _onScroll(ScrollNotification n) {
    // After a failure only Retry loads again: no silent retry per drag.
    if (_error == null && n.metrics.extentAfter < _prefetchPx) {
      unawaited(_load());
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty && _collections.isEmpty) {
      if (_error case final error?) {
        return BackendErrorView(
          error: error,
          stack: _stack,
          onRetry: _load,
          onLogin: widget.onLogin,
        );
      }
      if (_busy || _next != null) {
        return const Center(child: CircularProgressIndicator());
      }
      return EmptyState(
        icon: Icons.search_off,
        title: 'No results',
        message: 'Nothing found for "${widget.search.query}".',
      );
    }
    final rows = _rows();
    if (rows.isEmpty && _collections.isEmpty) {
      return const NoLocalMatch();
    }
    // Rows report themselves once on screen (ShownTrack): only those get
    // details. The app's own scope (stream prefetch) still hears every row.
    final outer = TrackShownScope.maybeOf(context);
    return TrackShownScope(
      onShown: (t) {
        outer?.call(t);
        _wantDetails(t.videoId);
      },
      child: _list(rows),
    );
  }

  Widget _list(List<Track> rows) => NotificationListener<ScrollNotification>(
    onNotification: _onScroll,
    child: ListingView(
      controller: _scroll,
      footer: pagingFooter(
        error: _error,
        stack: _stack,
        where: 'search',
        hasNext: _next != null,
        busy: _busy,
        plain: widget.local.isPlain,
        onLoad: _load,
      ),
      anchor: switch (_anchorId) {
        final id? =>
          rows.indexWhere((t) => t.videoId == id).clamp(0, rows.length),
        null => 0,
      },
      rows: ListingRows(
        backend: widget.backend,
        listing: Listing(items: rows, collections: List.of(_collections)),
        onPlayTracks: widget.onPlayTracks,
        onLogin: widget.onLogin,
      ),
    ),
  );
}
