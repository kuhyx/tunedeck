/// The footer under a paged list: error + Retry, "Load more", or a spinner.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:tunedeck_library/src/feedback_text.dart';
import 'package:tunedeck_library/src/retry_on_resume.dart';

/// Footer for a list paged by [onLoad]; null when there is nothing more.
///
/// A local filter ([plain] false) loads further pages only on request. A
/// failed page retries once each time the app returns to the foreground.
Widget? pagingFooter({
  required Object? error,
  required bool hasNext,
  required bool busy,
  required bool plain,
  required VoidCallback onLoad,
}) {
  if (error != null) {
    return RetryOnResume(
      onResume: onLoad,
      child: ListTile(
        leading: const Icon(Icons.error_outline),
        title: Text(errorText(error), maxLines: 2),
        trailing: TextButton(onPressed: onLoad, child: const Text('Retry')),
      ),
    );
  }
  if (!hasNext) return null;
  if (!busy && !plain) {
    return Center(
      child: TextButton(onPressed: onLoad, child: const Text('Load more')),
    );
  }
  return const Padding(
    padding: EdgeInsets.all(AppSpacing.md),
    child: Center(child: CircularProgressIndicator()),
  );
}
