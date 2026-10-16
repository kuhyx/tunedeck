import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tunedeck/host/core_channel.dart';

/// Phase-1 screen: shows the yt-dlp build the Python host is running and lets
/// the user pull the newest master build on demand.
class HostStatusPage extends StatefulWidget {
  /// Creates the page; [core] is injectable for tests.
  const new({this.core = const CoreChannel(), super.key});

  /// Channel to the Python host.
  final CoreChannel core;

  @override
  State<HostStatusPage> createState() => _HostStatusPageState();
}

class _HostStatusPageState extends State<HostStatusPage> {
  String _status = 'checking yt-dlp...';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run('ytdlp_version'));
  }

  Future<void> _run(String method) async {
    setState(() => _busy = true);
    String status;
    try {
      final result = await widget.core.call(method);
      final version = result['version'] as String?;
      status = version == null
          ? 'yt-dlp not downloaded yet'
          : 'yt-dlp $version';
    } on CoreError catch (e) {
      status = 'error: ${e.code} ${e.message}';
    }
    if (!mounted) return;
    setState(() {
      _status = status;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('tunedeck')),
      body: Center(child: Text(_status, key: const Key('ytdlp-status'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : () => _run('ytdlp_update'),
        icon: const Icon(Icons.system_update_alt),
        label: const Text('Update yt-dlp'),
      ),
    );
  }
}
