/// SponsorBlock segments and the app settings (DOCS-api.md Segment, Settings).
library;

import 'package:tunedeck_backend/src/music_models.dart';

/// The 11 SponsorBlock categories, in the contract's order.
enum SponsorCategory {
  /// Paid promotion.
  sponsor('sponsor', 'Sponsor'),

  /// Unpaid / self promotion.
  selfpromo('selfpromo', 'Self-promotion'),

  /// "Like and subscribe" reminders.
  interaction('interaction', 'Interaction reminder'),

  /// Intro animation / intermission.
  intro('intro', 'Intro'),

  /// End cards and credits.
  outro('outro', 'Outro'),

  /// Preview / recap.
  preview('preview', 'Preview'),

  /// Tangents and filler.
  filler('filler', 'Filler'),

  /// Non-music part of a music video.
  musicOfftopic('music_offtopic', 'Non-music section'),

  /// Whole video features something the creator gets for free.
  exclusiveAccess('exclusive_access', 'Exclusive access'),

  /// The point most people came for.
  poiHighlight('poi_highlight', 'Highlight'),

  /// Chapter labels.
  chapter('chapter', 'Chapter');

  new(this.wire, this.label);

  /// Wire name.
  final String wire;

  /// Display name.
  final String label;

  /// Categories skipped (or muted) automatically; the rest only label.
  bool get autoSkip => index <= musicOfftopic.index;

  /// Maps a wire name; `null` for categories this build does not know.
  static SponsorCategory? parse(Object? wire) {
    for (final c in values) {
      if (c.wire == wire) return c;
    }
    return null;
  }
}

/// What a segment asks the player to do.
enum SegmentAction {
  /// Seek past it.
  skip,

  /// Mute while inside it.
  mute,

  /// Describes the whole video (label only).
  full,

  /// A point (the highlight).
  poi,

  /// A chapter (label only).
  chapter,
}

Duration _seconds(Object? s) =>
    Duration(microseconds: ((s! as num) * 1e6).round());

/// One SponsorBlock segment.
class SponsorSegment {
  /// Creates a segment.
  const new({
    required this.category,
    required this.action,
    required this.start,
    required this.end,
    this.uuid = '',
    this.description,
  });

  /// Its category.
  final SponsorCategory category;

  /// What to do with it.
  final SegmentAction action;

  /// Start of the segment.
  final Duration start;

  /// End of the segment.
  final Duration end;

  /// SponsorBlock UUID (identifies it for undo).
  final String uuid;

  /// Chapter name, if any.
  final String? description;

  /// Whether [at] lies in `[start, end)`.
  bool contains(Duration at) => at >= start && at < end;

  /// Parses a JSON list, dropping segments with unknown category / action.
  static List<SponsorSegment> listFrom(Object? v) => [
    for (final j in (v as List<Object?>?) ?? const [])
      if (_parse(j! as Json) case final SponsorSegment s) s,
  ];

  static SponsorSegment? _parse(Json j) {
    final category = SponsorCategory.parse(j['category']);
    final action = SegmentAction.values.asNameMap()[j['action_type']];
    if (category == null || action == null) return null;
    return SponsorSegment(
      category: category,
      action: action,
      start: _seconds(j['start_s']),
      end: _seconds(j['end_s']),
      uuid: j['uuid'] as String? ?? '',
      description: j['description'] as String?,
    );
  }
}

/// Persisted preferences (core `settings.json`); everything defaults to on.
class AppSettings {
  /// Creates settings; absent categories count as on.
  const new({
    this.autoDownload = true,
    this.sponsorblock = true,
    this.categories = const {},
    this.encoderUrl = '',
    this.encoderToken = '',
  });

  /// Parses the contract's Settings shape.
  factory fromJson(Json j) => AppSettings(
    autoDownload: j['auto_download']! as bool,
    sponsorblock: j['sponsorblock']! as bool,
    categories: {
      for (final MapEntry(:key, :value)
          in (j['sponsor_categories']! as Json).entries)
        if (SponsorCategory.parse(key) case final SponsorCategory c)
          c: value! as bool,
    },
    encoderUrl: j['encoder_url'] as String? ?? '',
    encoderToken: j['encoder_token'] as String? ?? '',
  );

  /// The defaults (everything on).
  static const AppSettings defaults = AppSettings();

  /// "Download everything I play".
  final bool autoDownload;

  /// SponsorBlock master switch.
  final bool sponsorblock;

  /// Per-category switches.
  final Map<SponsorCategory, bool> categories;

  /// The PC encoder that shrinks downloads for the phone (`http://host:8779`);
  /// empty = the phone encodes on its own.
  final String encoderUrl;

  /// The PC encoder's token (`~/.local/state/tunedeck/encode_token` on the PC).
  final String encoderToken;

  /// Whether [c] is acted on: master switch and its own switch both on.
  bool categoryOn(SponsorCategory c) => sponsorblock && (categories[c] ?? true);

  /// A copy with some values replaced; [categories] are merged in.
  AppSettings copyWith({
    bool? autoDownload,
    bool? sponsorblock,
    Map<SponsorCategory, bool>? categories,
    String? encoderUrl,
    String? encoderToken,
  }) => AppSettings(
    autoDownload: autoDownload ?? this.autoDownload,
    sponsorblock: sponsorblock ?? this.sponsorblock,
    categories: {...this.categories, ...?categories},
    encoderUrl: encoderUrl ?? this.encoderUrl,
    encoderToken: encoderToken ?? this.encoderToken,
  );
}
