/// Data models and query/helper types for the Workout Marketplace.
library;

import 'dart:convert';

import 'program_model.dart';

int? _asInt(dynamic value) => (value as num?)?.toInt();

DateTime _parseDateTime(dynamic value) {
  if (value is DateTime) return value.toUtc();
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed.toUtc();
  }
  return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
}

List<String> _parseTags(dynamic value) {
  if (value is! List) return const [];
  final result = <String>[];
  for (final item in value) {
    final text = item?.toString().trim() ?? '';
    if (text.isNotEmpty) result.add(text);
    if (result.length >= 10) break;
  }
  return result;
}

Map<String, dynamic> _parsePayloadMap(dynamic value) {
  if (value is Map<String, dynamic>) return Map<String, dynamic>.from(value);
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  if (value is String && value.trim().isNotEmpty) {
    final decoded = jsonDecode(value);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry(k.toString(), v));
    }
  }
  return const {};
}

enum MarketplaceSort {
  popular('popular', 'Popular'),
  newest('newest', 'Newest');

  final String wireValue;
  final String label;
  const MarketplaceSort(this.wireValue, this.label);

  static MarketplaceSort fromWire(String? value) {
    for (final sort in values) {
      if (sort.wireValue == value) return sort;
    }
    return MarketplaceSort.popular;
  }
}

enum MarketplaceTrackStatus {
  published('published'),
  hidden('hidden'),
  removed('removed');

  final String wireValue;
  const MarketplaceTrackStatus(this.wireValue);

  static MarketplaceTrackStatus fromWire(String? value) {
    for (final status in values) {
      if (status.wireValue == value) return status;
    }
    return MarketplaceTrackStatus.published;
  }
}

enum MarketplaceReportReason {
  spam('spam', 'Spam or misleading'),
  unsafeTraining('unsafe_training', 'Unsafe training advice'),
  offensive('offensive', 'Offensive content'),
  brokenPlan('broken_plan', 'Broken or empty workout'),
  copyright('copyright', 'Copyright infringement'),
  other('other', 'Other');

  final String wireValue;
  final String label;
  const MarketplaceReportReason(this.wireValue, this.label);

  static MarketplaceReportReason fromWire(String? value) {
    for (final reason in values) {
      if (reason.wireValue == value) return reason;
    }
    return MarketplaceReportReason.other;
  }
}

class MarketplaceTrack {
  final String id;
  final String authorId;
  final String authorDisplayName;
  final String title;
  final String description;

  /// `'program'` or `'split'`.
  final String trackKind;
  final bool isRepeatingSplit;

  /// `'gym'`, `'home'`, `'both'`, or `null`.
  final String? setting;

  /// `'Beginner'`, `'Intermediate'`, `'Advanced'`, or `null`.
  final String? level;
  final int daysPerWeek;
  final int durationWeeks;
  final List<String> tags;
  final int latestVersion;
  final int importCount;
  final int reportCount;
  final MarketplaceTrackStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  const MarketplaceTrack({
    required this.id,
    required this.authorId,
    required this.authorDisplayName,
    required this.title,
    this.description = '',
    this.trackKind = 'program',
    this.isRepeatingSplit = false,
    this.setting,
    this.level,
    this.daysPerWeek = 1,
    this.durationWeeks = 1,
    this.tags = const [],
    this.latestVersion = 1,
    this.importCount = 0,
    this.reportCount = 0,
    this.status = MarketplaceTrackStatus.published,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isSplit => trackKind == 'split';
  bool get isPublished => status == MarketplaceTrackStatus.published;

  factory MarketplaceTrack.fromJson(Map<String, dynamic> json) {
    return MarketplaceTrack(
      id: (json['id'] ?? '').toString(),
      authorId: (json['author_id'] ?? '').toString(),
      authorDisplayName: (json['author_display_name'] ?? 'Coach').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      trackKind: (json['track_kind'] ?? 'program').toString(),
      isRepeatingSplit: json['is_repeating_split'] as bool? ?? false,
      setting: json['setting'] as String?,
      level: json['level'] as String?,
      daysPerWeek: (_asInt(json['days_per_week']) ?? 1).clamp(1, 7),
      durationWeeks: (_asInt(json['duration_weeks']) ?? 1).clamp(1, 52),
      tags: _parseTags(json['tags']),
      latestVersion: (_asInt(json['latest_version']) ?? 1).clamp(1, 1000000),
      importCount: (_asInt(json['import_count']) ?? 0).clamp(0, 1000000000),
      reportCount: (_asInt(json['report_count']) ?? 0).clamp(0, 1000000000),
      status: MarketplaceTrackStatus.fromWire(json['status'] as String?),
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'author_id': authorId,
    'author_display_name': authorDisplayName,
    'title': title,
    'description': description,
    'track_kind': trackKind,
    'is_repeating_split': isRepeatingSplit,
    'setting': setting,
    'level': level,
    'days_per_week': daysPerWeek,
    'duration_weeks': durationWeeks,
    'tags': tags,
    'latest_version': latestVersion,
    'import_count': importCount,
    'report_count': reportCount,
    'status': status.wireValue,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  MarketplaceTrack copyWith({
    String? authorDisplayName,
    String? title,
    String? description,
    String? trackKind,
    bool? isRepeatingSplit,
    String? setting,
    bool clearSetting = false,
    String? level,
    bool clearLevel = false,
    int? daysPerWeek,
    int? durationWeeks,
    List<String>? tags,
    int? latestVersion,
    int? importCount,
    int? reportCount,
    MarketplaceTrackStatus? status,
    DateTime? updatedAt,
  }) => MarketplaceTrack(
    id: id,
    authorId: authorId,
    authorDisplayName: authorDisplayName ?? this.authorDisplayName,
    title: title ?? this.title,
    description: description ?? this.description,
    trackKind: trackKind ?? this.trackKind,
    isRepeatingSplit: isRepeatingSplit ?? this.isRepeatingSplit,
    setting: clearSetting ? null : (setting ?? this.setting),
    level: clearLevel ? null : (level ?? this.level),
    daysPerWeek: daysPerWeek ?? this.daysPerWeek,
    durationWeeks: durationWeeks ?? this.durationWeeks,
    tags: tags ?? this.tags,
    latestVersion: latestVersion ?? this.latestVersion,
    importCount: importCount ?? this.importCount,
    reportCount: reportCount ?? this.reportCount,
    status: status ?? this.status,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

class MarketplaceTrackVersion {
  final String id;
  final String trackId;
  final int version;
  final String changelog;
  final Map<String, dynamic> payloadJson;
  final int exerciseCount;
  final DateTime createdAt;

  const MarketplaceTrackVersion({
    required this.id,
    required this.trackId,
    required this.version,
    this.changelog = '',
    required this.payloadJson,
    this.exerciseCount = 0,
    required this.createdAt,
  });

  factory MarketplaceTrackVersion.fromJson(Map<String, dynamic> json) {
    return MarketplaceTrackVersion(
      id: (json['id'] ?? '').toString(),
      trackId: (json['track_id'] ?? '').toString(),
      version: (_asInt(json['version']) ?? 1).clamp(1, 1000000),
      changelog: (json['changelog'] ?? '').toString(),
      payloadJson: _parsePayloadMap(json['payload_json']),
      exerciseCount: (_asInt(json['exercise_count']) ?? 0).clamp(0, 1000000),
      createdAt: _parseDateTime(json['created_at']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'track_id': trackId,
    'version': version,
    'changelog': changelog,
    'payload_json': payloadJson,
    'exercise_count': exerciseCount,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}

class MarketplaceTrackDetail {
  final MarketplaceTrack track;
  final MarketplaceTrackVersion latestVersion;
  final List<MarketplaceTrackVersion> versions;

  const MarketplaceTrackDetail({
    required this.track,
    required this.latestVersion,
    this.versions = const [],
  });

  factory MarketplaceTrackDetail.fromJson(Map<String, dynamic> json) {
    final track = MarketplaceTrack.fromJson(
      Map<String, dynamic>.from(json['track'] as Map),
    );
    final rawVersions = json['versions'] as List<dynamic>? ?? const [];
    final versions = [
      for (final v in rawVersions)
        MarketplaceTrackVersion.fromJson(Map<String, dynamic>.from(v as Map)),
    ];
    final latest = json['latest_version'] != null
        ? MarketplaceTrackVersion.fromJson(
            Map<String, dynamic>.from(json['latest_version'] as Map),
          )
        : (versions.isNotEmpty
              ? versions.first
              : MarketplaceTrackVersion(
                  id: '',
                  trackId: track.id,
                  version: track.latestVersion,
                  payloadJson: const {},
                  createdAt: track.updatedAt,
                ));
    return MarketplaceTrackDetail(
      track: track,
      latestVersion: latest,
      versions: versions.isEmpty ? [latest] : versions,
    );
  }

  Map<String, dynamic> toJson() => {
    'track': track.toJson(),
    'latest_version': latestVersion.toJson(),
    'versions': [for (final v in versions) v.toJson()],
  };
}

class MarketplaceQuery {
  final String search;

  /// `'program'`, `'split'`, or `null` for all.
  final String? trackKind;

  /// `'gym'`, `'home'`, `'both'`, or `null` for all.
  final String? setting;
  final int? daysPerWeek;
  final String? level;
  final MarketplaceSort sort;
  final int limit;
  final int offset;

  const MarketplaceQuery({
    this.search = '',
    this.trackKind,
    this.setting,
    this.daysPerWeek,
    this.level,
    this.sort = MarketplaceSort.popular,
    this.limit = 20,
    this.offset = 0,
  });

  bool get hasActiveFilters =>
      search.trim().isNotEmpty ||
      trackKind != null ||
      setting != null ||
      daysPerWeek != null ||
      level != null;

  String get cacheKey =>
      'list:${sort.wireValue}:${trackKind ?? '*'}:${setting ?? '*'}:${daysPerWeek?.toString() ?? '*'}:${level ?? '*'}:${search.trim().toLowerCase()}:$limit:$offset';

  MarketplaceQuery copyWith({
    String? search,
    String? trackKind,
    bool clearTrackKind = false,
    String? setting,
    bool clearSetting = false,
    int? daysPerWeek,
    bool clearDaysPerWeek = false,
    String? level,
    bool clearLevel = false,
    MarketplaceSort? sort,
    int? limit,
    int? offset,
  }) => MarketplaceQuery(
    search: search ?? this.search,
    trackKind: clearTrackKind ? null : (trackKind ?? this.trackKind),
    setting: clearSetting ? null : (setting ?? this.setting),
    daysPerWeek: clearDaysPerWeek ? null : (daysPerWeek ?? this.daysPerWeek),
    level: clearLevel ? null : (level ?? this.level),
    sort: sort ?? this.sort,
    limit: limit ?? this.limit,
    offset: offset ?? this.offset,
  );
}

class MarketplacePublishResult {
  final MarketplaceTrack track;
  final MarketplaceTrackVersion version;

  const MarketplacePublishResult({required this.track, required this.version});
}

class MarketplaceFeedResult {
  final List<MarketplaceTrack> tracks;
  final bool isFromCache;
  final DateTime? cachedAt;
  final String? errorMessage;

  const MarketplaceFeedResult({
    required this.tracks,
    this.isFromCache = false,
    this.cachedAt,
    this.errorMessage,
  });
}

class MarketplaceDetailResult {
  final MarketplaceTrackDetail? detail;
  final bool isFromCache;
  final DateTime? cachedAt;
  final String? errorMessage;

  const MarketplaceDetailResult({
    this.detail,
    this.isFromCache = false,
    this.cachedAt,
    this.errorMessage,
  });
}

/// Counts total exercise slots across all weeks/days/blocks in [track].
int countTrackExercises(ProgramModel track) {
  var count = 0;
  for (final week in track.weeks) {
    for (final day in week.days) {
      for (final block in day.blocks) {
        count += block.exercises.length;
      }
    }
  }
  return count;
}

/// Normalizes a raw `setting` string to the marketplace SQL enum or `null`.
String? normalizeMarketplaceSetting(String? raw) {
  final value = raw?.trim().toLowerCase();
  if (value == 'gym' || value == 'home' || value == 'both') return value;
  return null;
}

/// Normalizes a raw `level` string to the marketplace SQL enum or `null`.
String? normalizeMarketplaceLevel(String? raw) {
  final value = raw?.trim().toLowerCase();
  return switch (value) {
    'beginner' => 'Beginner',
    'intermediate' => 'Intermediate',
    'advanced' => 'Advanced',
    _ => null,
  };
}
