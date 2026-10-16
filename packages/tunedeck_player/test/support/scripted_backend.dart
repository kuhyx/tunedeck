import 'package:tunedeck_backend/tunedeck_backend.dart';

/// [FakeBackend] that records player-facing calls and can fail on demand.
class ScriptedBackend extends FakeBackend {
  /// Creates the backend.
  ScriptedBackend({super.loggedIn});

  /// Video ids passed to [extractAudio], in order.
  final List<String> extracted = [];

  /// Errors thrown by the next [extractAudio] calls, consumed in order.
  final List<Object> extractFailures = [];

  /// Errors thrown by the next [addHistoryItem] calls.
  final List<Object> historyFailures = [];

  /// Errors thrown by the next [rateSong] calls.
  final List<Object> rateFailures = [];

  /// Every rating sent.
  final List<(String, Rating)> ratings = [];

  @override
  Future<StreamInfo> extractAudio(String videoId) async {
    extracted.add(videoId);
    if (extractFailures.isNotEmpty) throw extractFailures.removeAt(0);
    final info = await super.extractAudio(videoId);
    return StreamInfo(
      url: '${info.url}?n=${extracted.length}',
      title: info.title,
      headers: const {'User-Agent': 'yt-dlp'},
      durationS: info.durationS,
    );
  }

  @override
  Future<void> addHistoryItem(String videoId) async {
    if (historyFailures.isNotEmpty) throw historyFailures.removeAt(0);
    await super.addHistoryItem(videoId);
  }

  @override
  Future<void> rateSong(String videoId, Rating rating) async {
    ratings.add((videoId, rating));
    if (rateFailures.isNotEmpty) throw rateFailures.removeAt(0);
    await super.rateSong(videoId, rating);
  }
}
