/// The Downloads screen's view: query, sort and kind filter, plus applying
/// it to a file list. Saved through the core (`downloads_view_set`).
library;

import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/downloads_query.dart';
import 'package:tunedeck_local/src/query_values.dart';

/// What the list is ordered by. (No "last played": nothing records plays.)
enum DownloadSort {
  /// Download date.
  added('Date added'),

  /// File size on disk.
  size('Size'),

  /// Length.
  duration('Duration'),

  /// Title, case-insensitive.
  title('Title'),

  /// Artist, case-insensitive.
  artist('Artist');

  new(this.label);

  /// Menu label.
  final String label;
}

/// Query text, sort key + direction and the kinds shown (empty = all).
class DownloadsView {
  /// Creates a view.
  const new({
    this.query = '',
    this.sort = DownloadSort.added,
    this.desc = true,
    this.kinds = const {},
  });

  /// Parses a saved view; anything unknown or mistyped reads as the default.
  factory fromJson(Json? j) {
    final kinds = j?['kinds'];
    return DownloadsView(
      query: j?['query'] is String ? j!['query']! as String : '',
      sort: DownloadSort.values.asNameMap()[j?['sort']] ?? DownloadSort.added,
      desc: j?['desc'] is! bool || j!['desc']! as bool,
      kinds: {
        if (kinds is List)
          for (final k in kinds)
            if (DownloadKind.values.asNameMap()[k] case final DownloadKind kind)
              kind,
      },
    );
  }

  /// Newest first, everything shown.
  static const DownloadsView initial = DownloadsView();

  /// The search box text.
  final String query;

  /// Sort key.
  final DownloadSort sort;

  /// Descending (biggest / newest / Z first).
  final bool desc;

  /// Kinds shown; empty shows every kind.
  final Set<DownloadKind> kinds;

  /// A copy with some values replaced.
  DownloadsView copyWith({
    String? query,
    DownloadSort? sort,
    bool? desc,
    Set<DownloadKind>? kinds,
  }) => DownloadsView(
    query: query ?? this.query,
    sort: sort ?? this.sort,
    desc: desc ?? this.desc,
    kinds: kinds ?? this.kinds,
  );

  /// The saved shape (DOCS-api.md `downloads_view_set`).
  Json toJson() => {
    'query': query,
    'sort': sort.name,
    'desc': desc,
    'kinds': [
      for (final k in DownloadKind.values)
        if (kinds.contains(k)) k.name,
    ],
  };
}

Comparable<Object>? _key(LocalTrack t, DownloadSort s) => switch (s) {
  DownloadSort.added => t.addedAt?.millisecondsSinceEpoch,
  DownloadSort.size => t.sizeBytes,
  DownloadSort.duration => t.durationS,
  DownloadSort.title => t.title.toLowerCase(),
  DownloadSort.artist => t.artist?.toLowerCase(),
};

int _tieBreak(LocalTrack a, LocalTrack b) {
  final byTitle = a.title.toLowerCase().compareTo(b.title.toLowerCase());
  return byTitle != 0 ? byTitle : a.path.compareTo(b.path);
}

/// [files] passing the kind filter and [query], ordered by [view]: unknown
/// values (no size, no date, ...) last in both directions, ties by title
/// then path.
List<LocalTrack> applyView(
  List<LocalTrack> files,
  DownloadsView view,
  DownloadQuery query,
) {
  return [
    for (final f in files)
      if ((view.kinds.isEmpty || view.kinds.contains(kindOf(f))) &&
          query.matches(f))
        f,
  ]..sort((a, b) {
    final (ka, kb) = (_key(a, view.sort), _key(b, view.sort));
    if (ka == null || kb == null) {
      return ka == kb ? _tieBreak(a, b) : (ka == null ? 1 : -1);
    }
    final c = ka.compareTo(kb);
    if (c == 0) return _tieBreak(a, b);
    return view.desc ? -c : c;
  });
}
