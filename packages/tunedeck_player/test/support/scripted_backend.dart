import 'package:flutter_test/flutter_test.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';

/// Waits until [backend] was asked for a stream, however busy the PC is, and
/// then until every other call of the same batch had its chance to run too.
Future<void> untilExtracted(ScriptedBackend backend) async {
  final waited = Stopwatch()..start();
  while (backend.extracted.isEmpty && waited.elapsed.inSeconds < 20) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  await pumpEventQueue();
}

/// [FakeBackend] that records player-facing calls and can fail on demand.
class ScriptedBackend extends FakeBackend {
  /// Creates the backend.
  ScriptedBackend({super.loggedIn});

  /// Video ids passed to [extractAudio], in order.
  final List<String> extracted = [];

  /// The [ExtractMode] of each [extractAudio] call, in order.
  final List<ExtractMode> extractModes = [];

  /// Errors thrown by the next [extractAudio] calls, consumed in order.
  final List<Object> extractFailures = [];

  /// Errors thrown by the next [addHistoryItem] calls.
  final List<Object> historyFailures = [];

  /// Errors thrown by the next [rateSong] calls.
  final List<Object> rateFailures = [];

  /// Every rating sent.
  final List<(String, Rating)> ratings = [];

  /// Video ids passed to [sponsorSegments], in order.
  final List<String> segmentCalls = [];

  /// When set, [sponsorSegments] waits for it before answering.
  Future<void>? segmentsGate;

  /// Untranslated titles [extractAudio] answers instead of the row title.
  final Map<String, String> titles = {};

  /// When set, [extractAudio] waits for it before answering (a slow resolve).
  Future<void>? extractGate;

  /// When set, [savePosition] waits for it before storing.
  Future<void>? positionSaveGate;

  /// Every [savePosition] call, in order (`positions` keeps only the last).
  final List<(String, Duration?)> positionSaves = [];

  @override
  Future<void> savePosition(String key, Duration? position) async {
    positionSaves.add((key, position));
    await positionSaveGate;
    await super.savePosition(key, position);
  }

  @override
  Future<List<SponsorSegment>> sponsorSegments(String videoId) async {
    segmentCalls.add(videoId);
    await segmentsGate;
    return super.sponsorSegments(videoId);
  }

  @override
  Future<StreamInfo> extractAudio(
    String videoId, {
    ExtractMode mode = ExtractMode.auto,
  }) async {
    extracted.add(videoId);
    extractModes.add(mode);
    if (extractGate case final gate?) await gate;
    if (extractFailures.isNotEmpty) throw extractFailures.removeAt(0);
    final info = await super.extractAudio(videoId, mode: mode);
    return StreamInfo(
      url: '${info.url}?n=${extracted.length}',
      title: titles[videoId] ?? info.title,
      headers: const {'User-Agent': 'yt-dlp'},
      durationS: info.durationS,
      source: mode == ExtractMode.ytdlp ? 'ytdlp' : 'innertube',
      aiDub: info.aiDub,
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
