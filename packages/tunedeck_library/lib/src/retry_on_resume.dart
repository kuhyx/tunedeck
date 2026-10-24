/// Re-runs a failed load when the app comes back to the foreground.
library;

import 'package:flutter/widgets.dart';

/// Shows [child] and calls [onResume] once per return to the foreground.
///
/// A load that failed while the app sat in the background (Android blocks
/// its network there) is stale the moment the user looks again.
class RetryOnResume extends StatefulWidget {
  /// Creates the wrapper.
  const new({required this.onResume, required this.child, super.key});

  /// Called on every `AppLifecycleState.resumed`.
  final VoidCallback onResume;

  /// The error view.
  final Widget child;

  @override
  State<RetryOnResume> createState() => _RetryOnResumeState();
}

class _RetryOnResumeState extends State<RetryOnResume> {
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: () => widget.onResume());
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
