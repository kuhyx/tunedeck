/// The editable queue: items, per-entry ids and the play order, kept in
/// step. Pure (no playback), so its invariants are property-tested alone.
library;

import 'dart:math';

import 'package:tunedeck_player/src/play_order.dart';
import 'package:tunedeck_player/src/queue_item.dart';

/// Supplies more items when an auto-extending queue (radio) runs low; gets
/// the last item in play order.
typedef QueueExtender = Future<List<QueueItem>> Function(QueueItem last);

/// One queue entry as the queue list shows it.
final class QueueEntry {
  /// Creates an entry.
  const new({required this.id, required this.item, required this.index});

  /// Unique per entry (the same song queued twice has two ids); stable
  /// across moves, so it can key a widget.
  final String id;

  /// The item.
  final QueueItem item;

  /// Its index in the natural (unshuffled) queue, for `jumpTo`.
  final int index;
}

/// [items] in natural order plus a [PlayOrder] over them.
///
/// Edits take positions in play order (what the queue list shows). With
/// shuffle off the play order is the natural order, so edits reorder
/// [items] themselves; with shuffle on a move only changes the play order
/// and turning shuffle off restores the natural order.
class QueueModel {
  /// Creates an empty queue; [random] seeds shuffles.
  new({Random? random}) : order = PlayOrder(random: random);

  /// Traversal order over [items].
  final PlayOrder order;

  /// The queue, natural order.
  final List<QueueItem> items = [];

  /// Entry ids, parallel to [items].
  final List<String> ids = [];

  int _serial = 0;

  /// Number of entries.
  int get length => items.length;

  /// Natural index of the current entry; `null` when empty.
  int? get current => order.current;

  /// Every entry, in play order.
  List<QueueEntry> get entries => [
    for (final i in order.order)
      QueueEntry(id: ids[i], item: items[i], index: i),
  ];

  List<String> _newIds(int count) => [
    for (var i = 0; i < count; i++) 'q${_serial++}',
  ];

  /// Replaces everything, positioned on natural index [start].
  void replace(List<QueueItem> more, {required int start}) {
    items
      ..clear()
      ..addAll(more);
    ids
      ..clear()
      ..addAll(_newIds(more.length));
    order.reset(more.length, more.isEmpty ? 0 : start);
  }

  /// Adds [more] at the end of both the natural and the play order.
  void append(List<QueueItem> more) {
    items.addAll(more);
    ids.addAll(_newIds(more.length));
    order.append(more.length);
  }

  /// Puts [more] right after the current entry in both orders ("play
  /// next"); an empty queue simply becomes [more].
  void insertNext(List<QueueItem> more) {
    final now = current;
    if (now == null) return replace(more, start: 0);
    items.insertAll(now + 1, more);
    ids.insertAll(now + 1, _newIds(more.length));
    order.insert(now + 1, more.length);
  }

  /// Moves the entry at play position [from] to [to].
  void move(int from, int to) {
    if (order.shuffled) return order.move(from, to);
    final now = ids[current!];
    items.insert(to, items.removeAt(from));
    ids.insert(to, ids.removeAt(from));
    order.reset(length, ids.indexOf(now));
  }

  /// Drops the entry at play position [position].
  void removeAt(int position) {
    final i = order.remove(position);
    items.removeAt(i);
    ids.removeAt(i);
  }

  /// Shuffle on / off (the current entry stays current).
  void setShuffle({required bool on}) => order.setShuffle(on: on);

  /// Id of the entry that plays after the current one.
  String? upcoming({required bool wrap}) =>
      switch (order.peekNext(wrap: wrap)) {
        final int i => ids[i],
        _ => null,
      };
}
