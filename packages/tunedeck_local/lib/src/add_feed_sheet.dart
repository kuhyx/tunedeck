/// Bottom sheet that subscribes to a podcast by URL or directory search.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';

/// Null when [raw] is an http(s) URL with a host, else the error to show.
String? validateFeedUrl(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return 'Paste a feed URL';
  final uri = Uri.tryParse(text);
  final ok =
      uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
  return ok ? null : 'Use an http(s) URL';
}

/// Opens [AddFeedSheet]; completes with the subscribed feed, or null.
Future<Feed?> showAddFeedSheet(BuildContext context, Backend backend) =>
    showModalBottomSheet<Feed>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AddFeedSheet(backend: backend),
    );

enum _Mode { url, search }

/// Two modes: paste an RSS URL, or search the podcast directory.
class AddFeedSheet extends StatefulWidget {
  /// Creates the sheet.
  const new({required this.backend, super.key});

  /// The host core.
  final Backend backend;

  @override
  State<AddFeedSheet> createState() => _AddFeedSheetState();
}

class _AddFeedSheetState extends State<AddFeedSheet> {
  final _text = TextEditingController();
  _Mode _mode = _Mode.url;
  bool _busy = false;
  String? _error;
  List<Feed>? _results;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on Object catch (e, s) {
      reportBreak(e, s, where: 'podcasts: add feed');
      if (mounted) setState(() => _error = errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _subscribe(String url) => _guard(() async {
    final feed = await widget.backend.rssSubscribe(url);
    if (mounted) Navigator.of(context).pop(feed);
  });

  void _subscribeUrl() {
    final invalid = validateFeedUrl(_text.text);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    unawaited(_subscribe(_text.text.trim()));
  }

  void _search() {
    final q = _text.text.trim();
    if (q.isEmpty) return;
    unawaited(
      _guard(() async {
        final found = await widget.backend.rssSearch(q);
        if (mounted) setState(() => _results = found);
      }),
    );
  }

  void _switch(Set<_Mode> m) => setState(() {
    _mode = m.single;
    _error = null;
    _results = null;
    _text.clear();
  });

  @override
  Widget build(BuildContext context) {
    final isUrl = _mode == _Mode.url;
    final results = _results;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<_Mode>(
              segments: const [
                ButtonSegment(
                  value: _Mode.url,
                  tooltip: 'RSS',
                  icon: Icon(Icons.rss_feed, semanticLabel: 'RSS URL'),
                ),
                ButtonSegment(
                  value: _Mode.search,
                  tooltip: 'Search',
                  icon: Icon(Icons.search, semanticLabel: 'Search'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: _switch,
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _text,
              autofocus: true,
              enabled: !_busy,
              keyboardType: isUrl ? TextInputType.url : TextInputType.text,
              textInputAction: isUrl
                  ? TextInputAction.done
                  : TextInputAction.search,
              onSubmitted: (_) => isUrl ? _subscribeUrl() : _search(),
              decoration: InputDecoration(
                prefixIcon: isUrl
                    ? const Icon(Icons.link, semanticLabel: 'Feed URL')
                    : const Icon(Icons.podcasts, semanticLabel: 'Podcast name'),
                errorText: _error,
                suffixIcon: isUrl
                    ? null
                    : IconButton(
                        tooltip: 'Search',
                        icon: const Icon(
                          Icons.search,
                          semanticLabel: 'Search podcasts',
                        ),
                        onPressed: _busy ? null : _search,
                      ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_busy) const LinearProgressIndicator(),
            if (isUrl)
              Tooltip(
                message: 'Subscribe',
                child: FilledButton(
                  onPressed: _busy ? null : _subscribeUrl,
                  child: const Icon(Icons.check, semanticLabel: 'Subscribe'),
                ),
              ),
            if (!isUrl && results != null && results.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Icon(
                  Icons.search_off,
                  size: AppSpacing.xxl,
                  color: Theme.of(context).colorScheme.outline,
                  semanticLabel: 'No podcasts found',
                ),
              ),
            if (!isUrl && results != null)
              for (final f in results)
                ListTile(
                  leading: FeedArtwork(url: f.artwork),
                  title: Text(f.title),
                  subtitle: f.author == null ? null : Text(f.author!),
                  trailing: const Icon(Icons.add),
                  enabled: !_busy,
                  onTap: () => unawaited(_subscribe(f.url)),
                ),
          ],
        ),
      ),
    );
  }
}
