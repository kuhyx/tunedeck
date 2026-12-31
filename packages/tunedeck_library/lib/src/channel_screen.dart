/// A YouTube channel: Videos / Live / Playlists tabs, newest first.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_library/src/callbacks.dart';
import 'package:tunedeck_library/src/channel_tab.dart';
import 'package:tunedeck_library/src/page_heading.dart';
import 'package:tunedeck_library/src/search_parts.dart';

/// Three paged tabs over `backend.channel(...)`.
class ChannelScreen extends StatefulWidget {
  /// Creates the screen; [title] shows until the first page names it.
  const new({
    required this.backend,
    required this.channelId,
    required this.onPlayTracks,
    this.title,
    this.onLogin,
    super.key,
  });

  /// Data source.
  final Backend backend;

  /// The channel (UC...) id.
  final String channelId;

  /// Start playback.
  final PlayTracks onPlayTracks;

  /// Known channel name.
  final String? title;

  /// Open the login screen.
  final VoidCallback? onLogin;

  @override
  State<ChannelScreen> createState() => _ChannelScreenState();
}

class _ChannelScreenState extends State<ChannelScreen> {
  late String _title = widget.title ?? 'Channel';

  void _named(String title) {
    if (title != _title) {
      setState(() => _title = title);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: ChannelTab.values.length,
    child: AppPage(
      name: _title,
      tabs: TabBar(
        tabs: [
          for (final t in ChannelTab.values)
            Tab(text: t.name[0].toUpperCase() + t.name.substring(1)),
        ],
      ),
      body: TabBarView(
        children: [
          for (final t in ChannelTab.values)
            TabKeepAlive(
              child: ChannelTabView(
                backend: widget.backend,
                channelId: widget.channelId,
                tab: t,
                header: PageHeading(_title),
                onTitle: _named,
                onPlayTracks: widget.onPlayTracks,
                onLogin: widget.onLogin,
              ),
            ),
        ],
      ),
    ),
  );
}
