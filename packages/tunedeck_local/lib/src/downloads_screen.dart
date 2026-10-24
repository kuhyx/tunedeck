/// In-progress and finished downloads, as a power-user file manager.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/delete_downloads.dart';
import 'package:tunedeck_local/src/download_job_tile.dart';
import 'package:tunedeck_local/src/download_row.dart';
import 'package:tunedeck_local/src/downloads_controller.dart';
import 'package:tunedeck_local/src/downloads_footer.dart';
import 'package:tunedeck_local/src/downloads_query.dart';
import 'package:tunedeck_local/src/downloads_toolbar.dart';
import 'package:tunedeck_local/src/downloads_view.dart';
import 'package:tunedeck_local/src/settings_controller.dart';
import 'package:tunedeck_local/src/sponsor_settings.dart';

/// Jobs this session started (progress, or error + retry), then finished
/// files filtered by kind chips and the query box, sorted, with sizes and
/// a count/size footer. Tapping a file plays the shown list from there;
/// long-press selects (bulk delete). The view is saved in the core.
class DownloadsScreen extends StatefulWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.downloads,
    required this.onPlayLocal,
    this.settings,
    this.trackBadge,
    super.key,
  });

  /// Leads a file's title (the app's "AI dub" badge); null shows none.
  final Widget? Function(LocalTrack track)? trackBadge;

  /// App settings; "Download everything I play" sits on top when set.
  final SettingsController? settings;

  /// The host core.
  final Backend backend;

  /// Shared download tracker.
  final DownloadsController downloads;

  /// Plays a queue of local files.
  final PlayLocal onPlayLocal;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  static const _saveDelay = Duration(milliseconds: 400);

  late Future<List<LocalTrack>> _files = widget.backend.downloadsList();
  late int _seenFinished = widget.downloads.finished;
  final _query = TextEditingController();
  DownloadsView _view = DownloadsView.initial;
  bool _touched = false;
  Timer? _save;
  final Set<String> _selected = {};
  bool _selecting = false;

  @override
  void initState() {
    super.initState();
    widget.downloads.addListener(_changed);
    unawaited(_restore());
  }

  @override
  void dispose() {
    widget.downloads.removeListener(_changed);
    if (_save?.isActive ?? false) {
      _save!.cancel();
      unawaited(_persist());
    }
    _query.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    Json? saved;
    try {
      saved = await widget.backend.loadDownloadsView();
    } on Object {
      return; // keep the default view
    }
    if (!mounted || _touched || saved == null) return;
    setState(() => _view = DownloadsView.fromJson(saved));
    _query.text = _view.query;
  }

  Future<void> _persist() async {
    try {
      await widget.backend.saveDownloadsView(_view.toJson());
    } on Object {
      // Not worth a toast: the view just won't survive a restart.
    }
  }

  void _setView(DownloadsView v) {
    setState(() {
      _view = v;
      _touched = true;
    });
    _save?.cancel();
    _save = Timer(_saveDelay, () => unawaited(_persist()));
  }

  void _changed() {
    final finished = widget.downloads.finished;
    if (finished != _seenFinished) {
      _seenFinished = finished;
      _reload();
    } else {
      setState(() {});
    }
  }

  void _reload() {
    setState(() {
      _files = widget.backend.downloadsList();
    });
  }

  void _toggle(LocalTrack t) => setState(() {
    if (!_selected.remove(t.path)) _selected.add(t.path);
    _selecting = _selected.isNotEmpty;
  });

  void _endSelection() => setState(() {
    _selected.clear();
    _selecting = false;
  });

  Future<void> _delete(List<LocalTrack> files) async {
    if (await deleteDownloads(context, widget.backend, files)) {
      _endSelection();
      _reload();
    }
  }

  Widget _row(List<LocalTrack> shown, int i) {
    final t = shown[i];
    return DownloadRow(
      track: t,
      selecting: _selecting,
      selected: _selected.contains(t.path),
      badge: widget.trackBadge?.call(t),
      onTap: _selecting ? () => _toggle(t) : () => widget.onPlayLocal(shown, i),
      onLongPress: () => _toggle(t),
      onDelete: () => unawaited(_delete([t])),
    );
  }

  /// Selection bar (shown files only count) above the still-usable toolbar.
  Widget _top(List<LocalTrack> shown, List<String> errors) {
    final toolbar = DownloadsToolbar(
      controller: _query,
      view: _view,
      errors: errors,
      onChanged: _setView,
    );
    if (!_selecting) return toolbar;
    final picked = [
      for (final t in shown)
        if (_selected.contains(t.path)) t,
    ];
    return Column(
      children: [
        SelectionBar(
          count: picked.length,
          bytes: totalBytes(picked),
          onClose: _endSelection,
          onSelectAll: () =>
              setState(() => _selected.addAll(shown.map((t) => t.path))),
          onDelete: picked.isEmpty ? null : () => unawaited(_delete(picked)),
        ),
        toolbar,
      ],
    );
  }

  Widget _list(List<LocalTrack> files) {
    final jobs = [
      for (final e in widget.downloads.jobs)
        if (e.job.state != JobState.done) e,
    ];
    final settings = widget.settings;
    final auto = settings == null ? null : AutoDownloadTile(settings: settings);
    if (jobs.isEmpty && files.isEmpty) {
      const empty = EmptyState(
        icon: Icons.download_done,
        title: 'No downloads yet',
        message: 'Downloaded songs and episodes play offline from here.',
      );
      if (auto == null) return empty;
      return Column(
        children: [
          auto,
          const Expanded(child: empty),
        ],
      );
    }
    final query = DownloadQuery.parse(_view.query, now: DateTime.now());
    final shown = applyView(files, _view, query);
    return Column(
      children: [
        _top(shown, query.errors),
        Expanded(
          child: ListView(
            children: [
              ?auto,
              if (jobs.isNotEmpty) const SectionHeader('In progress'),
              for (final e in jobs)
                DownloadJobTile(entry: e, downloads: widget.downloads),
              if (shown.isEmpty && files.isNotEmpty)
                const ListTile(title: Text('No downloads match')),
              for (var i = 0; i < shown.length; i++) _row(shown, i),
            ],
          ),
        ),
        DownloadsFooter(count: shown.length, bytes: totalBytes(shown)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Downloads'),
      actions: [
        IconButton(
          tooltip: 'Refresh downloads',
          icon: const Icon(Icons.refresh),
          onPressed: _reload,
        ),
      ],
    ),
    body: AsyncBody<List<LocalTrack>>(
      future: _files,
      onRetry: _reload,
      builder: (context, files) => _list(files),
    ),
  );
}
