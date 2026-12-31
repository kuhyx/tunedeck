/// In-progress and finished downloads, as a power-user file manager.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/delete_downloads.dart';
import 'package:tunedeck_local/src/download_tile.dart';
import 'package:tunedeck_local/src/downloads_controller.dart';
import 'package:tunedeck_local/src/downloads_footer.dart';
import 'package:tunedeck_local/src/downloads_jobs.dart';
import 'package:tunedeck_local/src/downloads_query.dart';
import 'package:tunedeck_local/src/downloads_toolbar.dart';
import 'package:tunedeck_local/src/downloads_view.dart';
import 'package:tunedeck_local/src/query_values.dart';
import 'package:tunedeck_local/src/settings_controller.dart';
import 'package:tunedeck_local/src/sponsor_settings.dart';

/// Finished files as one screen of tiles, by kind chips and query, sorted,
/// sizes + count footer (view saved in core); this session's jobs behind a
/// chip. Tap plays the shown list from there; long-press selects.
class DownloadsScreen extends StatefulWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.downloads,
    required this.onPlayLocal,
    this.settings,
    this.trackBadge,
    this.onDeleted,
    this.extraActions = const [],
    this.kindChips = DownloadKind.values,
    super.key,
  });

  /// The kinds offered as filter chips.
  final List<DownloadKind> kindChips;

  /// App bar actions before the screen's own.
  final List<Widget> extraActions;

  /// Leads a file's title (the app's "AI dub" badge); null shows none.
  final Widget? Function(LocalTrack track)? trackBadge;

  /// Told which files were deleted.
  final ValueChanged<List<LocalTrack>>? onDeleted;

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
      widget.onDeleted?.call(files);
      _endSelection();
      _reload();
    }
  }

  Widget _tile(List<LocalTrack> shown, int i) {
    final t = shown[i];
    return DownloadTile(
      key: ValueKey(t.path),
      track: t,
      selected: _selected.contains(t.path),
      badge: widget.trackBadge?.call(t),
      onTap: _selecting ? () => _toggle(t) : () => widget.onPlayLocal(shown, i),
      onLongPress: () => _toggle(t),
    );
  }

  /// The toolbar; while selecting, the selection bar covers it at the same
  /// height so the grid below never moves.
  Widget _top(List<LocalTrack> shown, List<String> errors, bool jobs) {
    final toolbar = DownloadsToolbar(
      controller: _query,
      view: _view,
      errors: errors,
      onChanged: _setView,
      leading: jobs ? JobsChip(downloads: widget.downloads) : null,
      kindChips: widget.kindChips,
    );
    if (!_selecting) return toolbar;
    final picked = [
      for (final t in shown)
        if (_selected.contains(t.path)) t,
    ];
    final bar = SelectionBar(
      count: picked.length,
      bytes: totalBytes(picked),
      onClose: _endSelection,
      onSelectAll: () =>
          setState(() => _selected.addAll(shown.map((t) => t.path))),
      onDelete: picked.isEmpty ? null : () => unawaited(_delete(picked)),
      onDetails: picked.length != 1
          ? null
          : () => showDownloadDetails(
              context,
              picked.single,
              onDelete: () => unawaited(_delete(picked)),
            ),
    );
    return SelectionBar.over(toolbar, bar);
  }

  /// The page's buttons, in its footer: the grid never scrolls, so nothing
  /// may float over it.
  List<Widget> _actions() => [
    ...widget.extraActions,
    if (widget.settings case final settings?)
      AutoDownloadAction(settings: settings),
    IconButton(
      tooltip: 'Refresh',
      icon: const Icon(Icons.refresh, semanticLabel: 'Refresh downloads'),
      onPressed: _reload,
    ),
  ];

  Widget _list(List<LocalTrack> files) {
    final jobs = widget.downloads.jobs.any((e) => e.job.state != JobState.done);
    final settings = widget.settings;
    if (!jobs && files.isEmpty) {
      const empty = EmptyIcon(
        Icons.download_outlined,
        semanticLabel: 'No downloads yet',
      );
      return Column(
        children: [
          if (settings != null) AutoDownloadTile(settings: settings),
          const Expanded(child: empty),
          DownloadsFooter(count: 0, bytes: 0, actions: _actions()),
        ],
      );
    }
    final query = DownloadQuery.parse(_view.query, now: DateTime.now());
    final shown = applyView(files, _view, query);
    return Column(
      children: [
        _top(shown, query.errors, jobs),
        Expanded(
          child: shown.isEmpty && files.isNotEmpty
              ? const EmptyIcon(
                  Icons.search_off,
                  semanticLabel: 'No downloads match',
                )
              : DownloadsGrid(
                  key: ValueKey(_view.toJson().toString()),
                  count: shown.length,
                  tile: (i) => _tile(shown, i),
                ),
        ),
        DownloadsFooter(
          count: shown.length,
          bytes: totalBytes(shown),
          actions: _actions(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AppPage(
    name: 'Downloads',
    body: AsyncBody<List<LocalTrack>>(
      future: _files,
      onRetry: _reload,
      where: 'downloads',
      builder: (context, files) => _list(files),
    ),
  );
}
