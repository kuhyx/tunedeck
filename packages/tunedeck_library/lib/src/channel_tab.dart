/// One channel tab, paged: the next page loads as the list end comes near.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/error_views.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/src/listing_view.dart';
import 'package:tunedeck_library/src/retry_on_resume.dart';

/// Start the next page when less than this much list is left below.
const double _prefetchPx = 600;

/// `backend.channel(channelId, tab, page: n)` for n = 0, 1, ... on scroll.
class ChannelTabView extends StatefulWidget {
  /// Creates the tab.
  const new({
    required this.backend,
    required this.channelId,
    required this.tab,
    required this.onPlayTracks,
    this.onTitle,
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// The channel.
  final String channelId;

  /// Which tab.
  final ChannelTab tab;

  /// Start playback (queue = the rows loaded so far).
  final PlayTracks onPlayTracks;

  /// Receives the channel name from the first page.
  final ValueChanged<String>? onTitle;

  /// Open the login screen.
  final VoidCallback? onLogin;

  @override
  State<ChannelTabView> createState() => _ChannelTabViewState();
}

class _ChannelTabViewState extends State<ChannelTabView> {
  final _scroll = ScrollController();
  final _items = <Track>[];
  final _collections = <Collection>[];
  int? _next = 0;
  var _busy = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final page = _next;
    if (page == null || _busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await widget.backend.channel(
        widget.channelId,
        widget.tab,
        page: page,
      );
      if (!mounted) {
        return;
      }
      if (p.title.isNotEmpty) {
        widget.onTitle?.call(p.title);
      }
      setState(() {
        _items.addAll(p.items);
        _collections.addAll(p.collections);
        _next = p.nextPage;
        _busy = false;
      });
      // A page too short to scroll never sends a scroll notification.
      WidgetsBinding.instance.addPostFrameCallback((_) => _fillViewport());
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _busy = false;
        });
      }
    }
  }

  void _fillViewport() {
    if (mounted &&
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

  Widget? _footer() {
    final error = _error;
    if (error != null) {
      return RetryOnResume(
        onResume: _load,
        child: ListTile(
          leading: const Icon(Icons.error_outline),
          title: Text(errorText(error), maxLines: 2),
          trailing: TextButton(onPressed: _load, child: const Text('Retry')),
        ),
      );
    }
    if (_next == null) {
      return null;
    }
    return const Padding(
      padding: EdgeInsets.all(AppSpacing.md),
      child: Center(child: CircularProgressIndicator()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (_items.isEmpty && _collections.isEmpty) {
      if (error != null) {
        return BackendErrorView(
          error: error,
          onRetry: _load,
          onLogin: widget.onLogin,
        );
      }
      if (_busy || _next != null) {
        return const Center(child: CircularProgressIndicator());
      }
      return EmptyState(
        icon: Icons.video_library_outlined,
        title: 'Nothing here yet',
        message: 'This channel has no ${widget.tab.name} to show.',
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: ListingView(
        controller: _scroll,
        footer: _footer(),
        rows: ListingRows(
          backend: widget.backend,
          // Copies: the loaded lists keep growing under a playing queue.
          listing: Listing(
            items: List.of(_items),
            collections: List.of(_collections),
          ),
          onPlayTracks: widget.onPlayTracks,
          onLogin: widget.onLogin,
        ),
      ),
    );
  }
}
