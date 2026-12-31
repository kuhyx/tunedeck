/// Which videos have a downloaded file, for the covers.
library;

import 'package:flutter/foundation.dart';

/// Downloaded file by YouTube video id. The app's download index fills it
/// after each load; every cover of such a video can then show offline.
final ValueNotifier<Map<String, String>> localCovers = ValueNotifier(const {});
