import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:glados/glados.dart'
    show ExploreConfig, Glados, IntAnys, ListAnys, any;
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_player/src/queue_model.dart';
import 'package:tunedeck_player/tunedeck_player.dart';

QueueItem song(String id) => LocalItem(
  LocalTrack(path: '/m/$id.m4a', title: id, source: TrackSource.local),
);

List<QueueItem> songs(Iterable<String> ids) => [for (final i in ids) song(i)];

/// Titles in play order.
List<String> played(QueueModel q) => [for (final e in q.entries) e.item.title];

/// The play order is a permutation of the natural indices.
bool isPermutation(QueueModel q) {
  final o = q.order.order;
  return o.length == q.length &&
      o.toSet().length == o.length &&
      o.every((i) => i >= 0 && i < q.length);
}

void main() {
  group('PlayOrder edits', () {
    test('insert shifts later indices and lands right after current', () {
      final o = PlayOrder()
        ..reset(4, 1)
        ..insert(2, 2);
      expect(o.order, [0, 1, 2, 3, 4, 5]);
      expect(o.current, 1);
      expect(o.peekNext(wrap: false), 2);
      expect(o.length, 6);
      expect(o.position, 1);
    });

    test('insert on an empty order starts at the inserted index', () {
      final o = PlayOrder()..insert(0, 2);
      expect(o.order, [0, 1]);
      expect(o.current, 0);
    });

    test('move keeps the current entry current', () {
      final o = PlayOrder()
        ..reset(4, 2)
        ..move(2, 0);
      expect(o.order, [2, 0, 1, 3]);
      expect(o.current, 2);
      o.move(3, 1);
      expect(o.order, [2, 3, 0, 1]);
      expect(o.position, 0);
    });

    test('remove before, at and after the current position', () {
      final o = PlayOrder()..reset(5, 2);
      expect(o.remove(0), 0); // before: current shifts down, stays current
      expect(o.order, [0, 1, 2, 3]);
      expect(o.current, 1);
      expect(o.remove(3), 3); // after
      expect(o.current, 1);
      expect(o.remove(1), 1); // current: the follower takes its place
      expect(o.order, [0, 1]);
      expect(o.current, 1);
      expect(o.remove(1), 1); // current and last: clamps back
      expect(o.current, 0);
      expect(o.remove(0), 0);
      expect(o.current, isNull);
      expect(o.position, 0);
    });
  });

  group('QueueModel', () {
    test('every entry gets a unique id, even the same song twice', () {
      final q = QueueModel()..replace(songs(['a', 'a']), start: 0);
      q
        ..append([song('a')])
        ..insertNext([song('a')]);
      final ids = [for (final e in q.entries) e.id];
      expect(ids.toSet(), hasLength(4));
      expect(q.ids, hasLength(4));
    });

    test('insertNext on an empty queue starts it', () {
      final q = QueueModel()..insertNext(songs(['a', 'b']));
      expect(played(q), ['a', 'b']);
      expect(q.current, 0);
      q.insertNext(const []);
      expect(q.length, 2);
    });

    test('insertNext is LIFO after current, shuffle or not', () {
      final q = QueueModel(random: Random(1))
        ..replace(songs(['a', 'b', 'c']), start: 0)
        ..insertNext([song('x')])
        ..insertNext([song('y')]);
      expect(played(q), ['a', 'y', 'x', 'b', 'c']);
      q
        ..setShuffle(on: true)
        ..insertNext([song('z')]);
      expect(played(q)[1], 'z');
      expect(q.items[q.current! + 1].title, 'z'); // natural: also next
    });

    test('move without shuffle reorders the natural queue', () {
      final q = QueueModel()
        ..replace(songs(['a', 'b', 'c', 'd']), start: 1)
        ..move(3, 0);
      expect([for (final i in q.items) i.title], ['d', 'a', 'b', 'c']);
      expect(q.items[q.current!].title, 'b');
      expect(q.order.order, [0, 1, 2, 3]);
    });

    test('move with shuffle only reorders the play order', () {
      final q = QueueModel(random: Random(2))
        ..replace(songs(['a', 'b', 'c', 'd']), start: 0)
        ..setShuffle(on: true);
      final before = played(q);
      q.move(3, 1);
      expect(played(q), [before[0], before[3], before[1], before[2]]);
      expect([for (final i in q.items) i.title], ['a', 'b', 'c', 'd']);
    });

    test('replace with nothing while shuffled leaves the order empty', () {
      // Shrunk by glados: [toggle shuffle, replace with 0 items].
      final q = QueueModel()
        ..setShuffle(on: true)
        ..replace(const [], start: 0);
      expect(q.current, isNull);
      expect(q.order.order, isEmpty);
    });

    test('removeAt drops the entry and its id', () {
      final q = QueueModel()
        ..replace(songs(['a', 'b', 'c']), start: 1)
        ..removeAt(0);
      expect(played(q), ['b', 'c']);
      expect(q.items[q.current!].title, 'b');
      expect(q.ids, hasLength(2));
      expect(q.upcoming(wrap: false), q.ids[1]);
      q.removeAt(1);
      expect(q.upcoming(wrap: false), isNull);
    });
  });

  // Ops: 0 insertNext, 1 add, 2 move, 3 remove, 4 toggle shuffle, 5 replace
  // with 0-2 items. Each int
  // is decoded against the current length so shrinking stays meaningful.
  Glados(
    any.list(any.intInRange(0, 1000)),
    ExploreConfig(numRuns: 300, random: Random(7)),
  ).test('random edits keep order, current and play-next invariants', (ops) {
    final q = QueueModel(random: Random(3))
      ..replace(songs(['s0', 's1', 's2']), start: 1);
    var serial = 0;
    for (final op in ops) {
      final kind = op % 6;
      final arg = op ~/ 6;
      final n = q.length;
      final cur = q.current == null ? null : q.ids[q.current!];
      var removedCurrent = false;
      switch (kind) {
        case 0:
          final added = [song('n${serial++}'), song('n${serial++}')];
          q.insertNext(added);
          // On an emptied queue the inserted items simply start it.
          final next = n == 0 ? q.current : q.order.peekNext(wrap: false);
          expect(identical(q.items[next!], added.first), isTrue);
        case 1:
          q.append([song('a${serial++}')]);
        case 2:
          if (n > 0) q.move(arg % n, (arg ~/ 7) % n);
        case 3:
          if (n > 0) {
            final pos = arg % n;
            removedCurrent = pos == q.order.position;
            q.removeAt(pos);
          }
        case 4:
          q.setShuffle(on: !q.order.shuffled);
        case _:
          final fresh = [for (var i = 0; i < arg % 3; i++) song('r$i')];
          q.replace(fresh, start: 0);
          removedCurrent = true;
          expect(q.current, fresh.isEmpty ? isNull : 0);
      }
      expect(isPermutation(q), isTrue, reason: 'op $op');
      expect(q.ids.toSet(), hasLength(q.length));
      if (cur != null && !removedCurrent) {
        expect(q.ids[q.current!], cur, reason: 'op $op moved current');
      }
      if (!q.order.shuffled) {
        expect(q.order.order, List.generate(q.length, (i) => i));
      }
    }
  });
}
