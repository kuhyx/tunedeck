/// The Settings "yt-dlp" section: version + "Update yt-dlp (master)".
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/reported_error.dart';
import 'package:tunedeck_local/src/retry_on_resume.dart';

/// How often Settings re-asks for the yt-dlp version while it is missing.
const Duration versionPollInterval = Duration(seconds: 3);

/// Polls before giving up (~2 min, the launch-time download's budget).
const int versionPollLimit = 40;

/// Spoken label of the "missing" icon shown when no yt-dlp appeared within
/// the poll budget (never painted: textgate).
const String ytdlpMissingText = 'Not installed: tap "Update yt-dlp (master)"';

/// yt-dlp version and the update button. Loads on its own: a failed version
/// read is an error row (Retry, and again on resume) while Update stays
/// usable; an update that failed on the network is retried on the next
/// return to the foreground (once per resume).
class YtdlpSection extends StatefulWidget {
  /// Creates the section.
  const new({required this.backend, super.key});

  /// The host core.
  final Backend backend;

  @override
  State<YtdlpSection> createState() => _YtdlpSectionState();
}

class _YtdlpSectionState extends State<YtdlpSection> {
  String? _version;
  Object? _versionError;
  StackTrace? _versionStack;
  bool _loaded = false;
  bool _updating = false;
  String? _updateMessage;
  // The failed update's error + stack: reported once, copyable.
  (Object, StackTrace)? _updateError;
  bool _retryUpdate = false;
  late final AppLifecycleListener _lifecycle;

  // A fresh install has no yt-dlp until CoreHost.onLaunch's ytdlp_update
  // finishes downloading it, so a missing version is re-asked for a while.
  Timer? _poll;
  int _polls = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    unawaited(_load());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _poll?.cancel();
    super.dispose();
  }

  void _onResume() {
    if (!_retryUpdate || _updating) return;
    _retryUpdate = false;
    unawaited(_update());
  }

  Future<void> _load() async {
    if (_versionError != null) setState(() => _versionError = null);
    try {
      final version = await widget.backend.ytdlpVersion();
      if (!mounted) return;
      setState(() {
        _version ??= version;
        _loaded = true;
      });
      if (version == null) _startPolling();
    } on Object catch (e, s) {
      if (mounted) {
        setState(() {
          _versionError = e;
          _versionStack = s;
        });
      }
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _polls = 0;
    _poll = Timer.periodic(versionPollInterval, (_) => unawaited(_pollOnce()));
  }

  Future<void> _pollOnce() async {
    if (++_polls >= versionPollLimit) _poll?.cancel();
    String? version;
    try {
      version = await widget.backend.ytdlpVersion();
    } on Object {
      // Transient (core busy swapping the zipapp): the next poll retries.
    }
    if (!mounted) return;
    if (version != null) _poll?.cancel();
    setState(() => _version ??= version);
  }

  Future<void> _update() async {
    setState(() => _updating = true);
    try {
      final v = await widget.backend.ytdlpUpdate();
      _poll?.cancel();
      _version = v;
      _versionError = null;
      _loaded = true;
      _updateMessage = 'Updated to $v';
      _updateError = null;
    } on Object catch (e, s) {
      _updateMessage = 'Update failed: ${errorText(e)}';
      _updateError = (e, s);
      final cause = unwrapError(e);
      _retryUpdate =
          cause is BackendException && cause.code == ErrorCode.network;
    }
    if (mounted) setState(() => _updating = false);
  }

  Widget _versionRow() {
    if (_versionError case final e? when _version == null) {
      return SectionErrorTile(
        area: 'ytdlp_version',
        icon: Icons.terminal,
        error: e,
        stack: _versionStack,
        onRetry: _load,
      );
    }
    // The version string is data; while it is unknown a spinner (checking,
    // downloading master) stands in for the old status words.
    final version = _version;
    final busy = !_loaded || (_poll?.isActive ?? false);
    return ListTile(
      leading: const Icon(Icons.terminal, semanticLabel: 'yt-dlp version'),
      title: version != null
          ? Text(version)
          : busy
          ? const Align(
              alignment: Alignment.centerLeft,
              child: SizedBox.square(
                dimension: AppSpacing.lg,
                child: CircularProgressIndicator(
                  key: Key('ytdlp-busy'),
                  semanticsLabel: 'Downloading newest master',
                ),
              ),
            )
          : Align(
              alignment: Alignment.centerLeft,
              child: Icon(
                Icons.warning_amber,
                key: const Key('ytdlp-missing'),
                color: Theme.of(context).colorScheme.error,
                semanticLabel: ytdlpMissingText,
              ),
            ),
    );
  }

  Widget _updateRow(String msg) {
    final failed = _updateError;
    final text = Text(
      msg,
      style: TextStyle(
        color: failed == null ? null : Theme.of(context).colorScheme.error,
      ),
    );
    if (failed == null) {
      return Padding(padding: const EdgeInsets.all(AppSpacing.md), child: text);
    }
    const where = 'settings: yt-dlp update';
    return ReportedError(
      error: failed.$1,
      stack: failed.$2,
      where: where,
      child: Padding(
        padding: const EdgeInsets.only(left: AppSpacing.md),
        child: Row(
          children: [
            Expanded(child: text),
            CopyForClaudeButton(
              error: failed.$1,
              stack: failed.$2,
              where: where,
              compact: true,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final msg = _updateMessage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _versionRow(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            children: [
              Tooltip(
                message: 'Update',
                child: FilledButton.tonal(
                  onPressed: _updating ? null : () => unawaited(_update()),
                  child: const Icon(
                    Icons.system_update,
                    semanticLabel: 'Update yt-dlp (master)',
                  ),
                ),
              ),
              if (_updating) ...[
                const SizedBox(width: AppSpacing.md),
                const SizedBox.square(
                  dimension: AppSpacing.lg,
                  child: CircularProgressIndicator(),
                ),
              ],
            ],
          ),
        ),
        if (msg != null) _updateRow(msg),
      ],
    );
  }
}
