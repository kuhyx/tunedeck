/// yt-dlp, account and host-capability settings.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/account_section.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/downloads_audit.dart';
import 'package:tunedeck_local/src/encoder_tile.dart';
import 'package:tunedeck_local/src/retry_on_resume.dart';
import 'package:tunedeck_local/src/settings_controller.dart';
import 'package:tunedeck_local/src/sponsor_settings.dart';
import 'package:tunedeck_local/src/ytdlp_section.dart';

/// Spoken in place of every YouTube row on hosts without YouTube access; the
/// screen shows a "blocked" sign beside the name.
const String youtubeDisabledSemantics =
    'YouTube disabled on this device (blocked by design)';

/// yt-dlp version + "Update yt-dlp (master)", YouTube Music login state, and
/// a capabilities row. With `youtube_available == false` the YouTube rows are
/// replaced by one blocked row and the backend's YouTube methods are
/// never called.
///
/// Every section loads and fails on its own, so a YouTube outage (Android
/// blocking the app's network) only turns the account row into an error:
/// yt-dlp, downloads and [extraTiles] stay usable. Capabilities that fail
/// to load count as YouTube available (each section then reports its own
/// failure).
class SettingsScreen extends StatefulWidget {
  /// Creates the screen.
  const new({
    required this.backend,
    required this.onLogin,
    this.settings,
    this.extraTiles = const [],
    super.key,
  });

  /// The host core.
  final Backend backend;

  /// App settings; the SponsorBlock section is shown when set (YouTube only).
  final SettingsController? settings;

  /// Runs the app's login flow; auth status is reloaded when it completes.
  final Future<void> Function() onLogin;

  /// Rows of the "Diagnostics" section (copy logs, upload logs, ...), shown
  /// last; no section when empty.
  final List<Widget> extraTiles;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Capabilities? _caps;
  Object? _capsError;
  StackTrace? _capsStack;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCaps());
  }

  Future<void> _loadCaps() async {
    try {
      final caps = await widget.backend.capabilities();
      if (mounted) {
        setState(() {
          _caps = caps;
          _capsError = null;
        });
      }
    } on Object catch (e, s) {
      if (mounted) {
        setState(() {
          _capsError = e;
          _capsStack = s;
        });
      }
    }
  }

  Widget _device(bool yt) {
    if (_capsError case final e?) {
      return SectionErrorTile(
        area: 'device_capabilities',
        icon: Icons.phone_android,
        error: e,
        stack: _capsStack,
        onRetry: () => unawaited(_loadCaps()),
      );
    }
    // What this device can do, as pictograms (textgate): YouTube in the
    // primary colour when available, a red block when disabled; podcasts
    // and local files always work.
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(
        yt ? Icons.smart_display : Icons.block,
        key: Key(yt ? 'youtube-available' : 'youtube-disabled'),
        color: yt ? scheme.primary : scheme.error,
        semanticLabel: yt ? 'YouTube: available' : 'YouTube: disabled',
      ),
      title: Row(
        children: [
          if (yt) ...const [
            Icon(Icons.library_music_outlined),
            SizedBox(width: AppSpacing.sm),
            Icon(Icons.download_outlined),
            SizedBox(width: AppSpacing.sm),
          ],
          const Icon(Icons.podcasts),
          const SizedBox(width: AppSpacing.sm),
          const Icon(Icons.folder_outlined),
        ],
      ),
    );
  }

  List<Widget> _diagnostics() => [
    if (widget.extraTiles.isNotEmpty) ...[
      const SectionIcon(
        Icons.bug_report_outlined,
        semanticLabel: 'Diagnostics',
      ),
      ...widget.extraTiles,
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final caps = _caps;
    final known = caps != null || _capsError != null;
    final yt = caps?.youtubeAvailable ?? true;
    return Scaffold(
      appBar: AppBar(),
      body: !known
          ? const Center(child: AppProgress())
          // Not a lazy ListView: the sections own state (a pending update
          // retry, the version poll) that must survive being scrolled away.
          : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionIcon(
                    Icons.phone_android,
                    semanticLabel: 'This device',
                  ),
                  _device(yt),
                  if (!yt)
                    const ListTile(
                      leading: Icon(
                        Icons.block,
                        semanticLabel: youtubeDisabledSemantics,
                      ),
                      title: Text('YouTube'),
                    ),
                  if (yt) YtdlpSection(backend: widget.backend),
                  if (yt) RecheckDownloadsTile(backend: widget.backend),
                  if (widget.settings case final SettingsController s when yt)
                    EncoderTile(settings: s),
                  if (yt)
                    AccountSection(
                      backend: widget.backend,
                      onLogin: widget.onLogin,
                    ),
                  if (widget.settings case final SettingsController s when yt)
                    SponsorBlockSettings(settings: s),
                  ..._diagnostics(),
                ],
              ),
            ),
    );
  }
}
