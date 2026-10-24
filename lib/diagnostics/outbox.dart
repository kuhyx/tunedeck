/// Error reports waiting for upload: one file each, deleted after a 2xx.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Sends one queued report; true means the server answered 2xx.
typedef OutboxSend = Future<bool> Function(String name, String content);

/// A directory of queued reports plus `recent.json` (signature -> when it
/// was last queued), so a crash loop cannot flood the server.
class Outbox {
  /// Queues into [dir]; [clock] is injectable for tests.
  new(
    this.dir, {
    required this._clock,
    this.dedupe = const Duration(hours: 1),
    this.maxFiles = 50,
  });

  /// Where queued reports live.
  final Directory dir;

  /// The same signature is not queued again within this window.
  final Duration dedupe;

  /// Oldest reports are dropped beyond this many.
  final int maxFiles;

  final DateTime Function() _clock;
  Future<int>? _flushing;

  static const String _recentName = 'recent.json';

  File get _recent => File('${dir.path}/$_recentName');

  /// Queues [content] as [name] unless [signature] was queued within
  /// [dedupe]; returns whether it was queued.
  Future<bool> enqueue(String name, String signature, String content) async {
    await dir.create(recursive: true);
    final now = _clock().toUtc();
    final recent = await _readRecent();
    final last = DateTime.tryParse(recent[signature] ?? '');
    if (last != null && now.difference(last) < dedupe) return false;
    final part = File('${dir.path}/$name.part');
    await part.writeAsString(content, flush: true);
    await part.rename('${dir.path}/$name');
    recent
      ..[signature] = now.toIso8601String()
      ..removeWhere((_, t) => now.difference(DateTime.parse(t)) >= dedupe);
    await _recent.writeAsString(jsonEncode(recent));
    await _prune();
    return true;
  }

  Future<Map<String, String>> _readRecent() async {
    try {
      return (jsonDecode(await _recent.readAsString()) as Map)
          .cast<String, String>();
    } on Object {
      return {};
    }
  }

  /// Queued report names, oldest first (names start with the timestamp
  /// after the device id, so name order is time order).
  Future<List<String>> pending() async {
    if (!dir.existsSync()) return [];
    final names = [
      await for (final f in dir.list())
        if (f is File && f.path.endsWith('.md')) f.uri.pathSegments.last,
    ];
    return names..sort();
  }

  Future<void> _prune() async {
    final names = await pending();
    if (names.length <= maxFiles) return;
    for (final n in names.take(names.length - maxFiles)) {
      await File('${dir.path}/$n').delete();
    }
  }

  /// Sends every queued report, oldest first, deleting each on success and
  /// stopping at the first failure (the network is likely still down).
  /// Concurrent calls share one run. Returns how many were sent.
  Future<int> flush(OutboxSend send) =>
      _flushing ??= _flush(send).whenComplete(() => _flushing = null);

  Future<int> _flush(OutboxSend send) async {
    var sent = 0;
    for (final name in await pending()) {
      final file = File('${dir.path}/$name');
      bool ok;
      try {
        ok = await send(name, await file.readAsString());
      } on Object {
        ok = false;
      }
      if (!ok) break;
      await file.delete();
      sent++;
    }
    return sent;
  }
}
