/// Local order and minimums over search rows already loaded (no new search).
library;

import 'package:tunedeck_backend/tunedeck_backend.dart';

/// How loaded rows are ordered on the device.
enum LocalOrder {
  /// The order the search answered.
  found('As found'),

  /// Most views first.
  views('Most views'),

  /// Most comments first (known once `video_details` answered).
  comments('Most comments'),

  /// Newest upload first.
  newest('Newest'),

  /// Oldest upload first.
  oldest('Oldest'),

  /// Longest first.
  longest('Longest'),

  /// Shortest first.
  shortest('Shortest');

  new(this.label);

  /// Menu text.
  final String label;
}

/// A local order plus minimums; rows missing a value sort last and fail
/// every minimum on that value (unknown is never treated as enough).
class LocalView {
  /// Creates the view; the defaults change nothing.
  const new({
    this.order = LocalOrder.found,
    this.minViews,
    this.minComments,
    this.duration,
  });

  /// Row order.
  final LocalOrder order;

  /// Hide rows with fewer (or unknown) views.
  final int? minViews;

  /// Hide rows with fewer (or unknown) comments.
  final int? minComments;

  /// Keep only rows of this length bucket.
  final YoutubeDuration? duration;

  /// Whether [apply] returns its input unchanged.
  bool get isPlain =>
      order == LocalOrder.found &&
      minViews == null &&
      minComments == null &&
      duration == null;

  /// A copy with some fields replaced (pass the new value, even `null`).
  LocalView copy({
    LocalOrder? order,
    (int?,)? minViews,
    (int?,)? minComments,
    (YoutubeDuration?,)? duration,
  }) => LocalView(
    order: order ?? this.order,
    minViews: minViews == null ? this.minViews : minViews.$1,
    minComments: minComments == null ? this.minComments : minComments.$1,
    duration: duration == null ? this.duration : duration.$1,
  );

  /// This view under YouTube's [sort]. YouTube orders each page on its own
  /// (view count) or not at all (upload date: code 2 comes back in relevance
  /// order), so unless a local order is chosen the loaded rows of every page
  /// are ordered here by the same key; an explicit local order wins.
  LocalView under(YoutubeSort? sort) => order != LocalOrder.found
      ? this
      : switch (sort) {
          .viewCount => copy(order: LocalOrder.views),
          .uploadDate => copy(order: LocalOrder.newest),
          .relevance || null => this,
        };

  bool _keeps(Track t) {
    bool atLeast(int? value, int? min) =>
        min == null || (value != null && value >= min);
    final d = duration;
    return atLeast(t.viewCount, minViews) &&
        atLeast(t.commentCount, minComments) &&
        (d == null || (t.durationS != null && d.holds(t.durationS!)));
  }

  /// `(key, descending)`; a null key sorts after every known one.
  (Comparable<Object>? Function(Track), bool)? get _key => switch (order) {
    .found => null,
    .views => ((t) => t.viewCount, true),
    .comments => ((t) => t.commentCount, true),
    .newest => ((t) => t.published, true),
    .oldest => ((t) => t.published, false),
    .longest => ((t) => t.durationS, true),
    .shortest => ((t) => t.durationS, false),
  };

  /// The rows this view shows, in its order (stable for ties).
  List<Track> apply(List<Track> rows) {
    final kept = [
      for (final (i, t) in rows.indexed)
        if (_keeps(t)) (i, t),
    ];
    final key = _key;
    if (key != null) {
      final (of, descending) = key;
      kept.sort((a, b) {
        final (x, y) = (of(a.$2), of(b.$2));
        final byKey = switch ((x, y)) {
          (null, null) => 0,
          (null, _) => 1,
          (_, null) => -1,
          (final x?, final y?) => descending ? y.compareTo(x) : x.compareTo(y),
        };
        return byKey != 0 ? byKey : a.$1.compareTo(b.$1);
      });
    }
    return [for (final (_, t) in kept) t];
  }
}
