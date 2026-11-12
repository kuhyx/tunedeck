/// The all-of-YouTube search tab: Videos / Channels / Playlists, and for
/// videos YouTube's own sort and filters plus local order and minimums.
library;

import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/search_arrange.dart';
import 'package:tunedeck_library/src/search_menus.dart';
import 'package:tunedeck_library/src/search_parts.dart';
import 'package:tunedeck_library/src/youtube_query.dart';
import 'package:tunedeck_library/src/youtube_results.dart';

const List<(YoutubeSort?, String)> _sortOptions = [
  (null, 'Relevance'),
  (YoutubeSort.uploadDate, 'Upload date'),
  (YoutubeSort.viewCount, 'View count'),
];

const List<(YoutubeUploaded?, String)> _uploadedOptions = [
  (null, 'Any'),
  (YoutubeUploaded.hour, 'Last hour'),
  (YoutubeUploaded.today, 'Today'),
  (YoutubeUploaded.week, 'This week'),
  (YoutubeUploaded.month, 'This month'),
  (YoutubeUploaded.year, 'This year'),
];

/// `backend.searchYoutube(query, ...)` behind filter chips; videos play
/// audio-only, channels and playlists open their pages.
class YoutubeSearchTab extends StatefulWidget {
  /// Creates the tab for the committed [query].
  const new({
    required this.backend,
    required this.query,
    required this.onPlayTracks,
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// Committed search text; empty shows the prompt.
  final String query;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Open the login screen.
  final VoidCallback? onLogin;

  @override
  State<YoutubeSearchTab> createState() => _YoutubeSearchTabState();
}

class _YoutubeSearchTabState extends State<YoutubeSearchTab> {
  YoutubeFilter _filter = YoutubeFilter.videos;
  YoutubeSort? _sort;
  YoutubeUploaded? _uploaded;
  YoutubeDuration? _duration;
  var _local = const LocalView();

  bool get _videos => _filter == YoutubeFilter.videos;

  Widget _videoOptions() => OptionRow(
    children: [
      OptionMenu<YoutubeSort?>(
        semanticLabel: 'Sort',
        icon: Icons.sort,
        options: _sortOptions,
        value: _sort,
        onChanged: (v) => setState(() => _sort = v),
      ),
      OptionMenu<YoutubeUploaded?>(
        semanticLabel: 'Uploaded',
        icon: Icons.upload,
        options: _uploadedOptions,
        value: _uploaded,
        onChanged: (v) => setState(() => _uploaded = v),
      ),
      OptionMenu<YoutubeDuration?>(
        semanticLabel: 'Length',
        icon: Icons.schedule,
        options: durationOptions,
        value: _duration,
        onChanged: (v) => setState(() => _duration = v),
      ),
      ...localMenus(
        _local,
        (v) => setState(() => _local = v),
        orders: LocalOrder.values,
        withComments: true,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final query = widget.query;
    final search = YoutubeQuery(
      query: query,
      filter: _filter,
      sort: _videos ? _sort : null,
      uploaded: _videos ? _uploaded : null,
      duration: _videos ? _duration : null,
    );
    return Column(
      children: [
        FilterChips(
          values: YoutubeFilter.values,
          selected: _filter,
          onSelected: (f) => setState(() => _filter = f),
        ),
        if (_videos && query.isNotEmpty) _videoOptions(),
        Expanded(
          child: query.isEmpty
              ? const SearchPrompt()
              : YoutubeResults(
                  key: ValueKey(search.key),
                  backend: widget.backend,
                  search: search,
                  local: _videos ? _local : const LocalView(),
                  onPlayTracks: widget.onPlayTracks,
                  onLogin: widget.onLogin,
                ),
        ),
      ],
    );
  }
}
