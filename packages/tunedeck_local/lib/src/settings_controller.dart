/// The app settings (core `settings_get` / `settings_set`) as a notifier.
library;

import 'package:flutter/foundation.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Holds [value] (defaults until [load] answers). Updates are optimistic:
/// the switch flips at once and reverts if the core refuses.
class SettingsController extends ChangeNotifier {
  /// Creates a controller over [backend].
  new(this.backend);

  /// The host core.
  final Backend backend;

  /// The current settings.
  AppSettings value = AppSettings.defaults;

  /// Reads the persisted settings; a failure keeps the defaults (all on).
  Future<void> load() async {
    try {
      value = await backend.settings();
    } on Object {
      return;
    }
    notifyListeners();
  }

  /// Changes some settings; reverts and rethrows when saving fails.
  Future<void> update({
    bool? autoDownload,
    bool? sponsorblock,
    Map<SponsorCategory, bool>? categories,
    String? encoderUrl,
    String? encoderToken,
  }) async {
    final before = value;
    value = value.copyWith(
      autoDownload: autoDownload,
      sponsorblock: sponsorblock,
      categories: categories,
      encoderUrl: encoderUrl,
      encoderToken: encoderToken,
    );
    notifyListeners();
    try {
      value = await backend.updateSettings(
        autoDownload: autoDownload,
        sponsorblock: sponsorblock,
        categories: categories,
        encoderUrl: encoderUrl,
        encoderToken: encoderToken,
      );
    } on Object {
      value = before;
      rethrow;
    } finally {
      notifyListeners();
    }
  }
}
