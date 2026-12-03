import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/models/marketplace_model.dart';

const int marketplaceMaxPayloadBytes = 262144;

class MarketplaceException implements Exception {
  final String message;
  const MarketplaceException(this.message);

  @override
  String toString() => message;
}

class MarketplaceNotConfiguredException extends MarketplaceException {
  const MarketplaceNotConfiguredException()
    : super(
        'Community Marketplace is not configured in this build. '
        'Add SUPABASE_URL and SUPABASE_ANON_KEY to connect.',
      );
}

class MarketplaceOfflineException extends MarketplaceException {
  const MarketplaceOfflineException([
    super.message = 'You are offline. Connect to the internet and try again.',
  ]);
}

/// Returns `true` when [error] represents connectivity loss or network timeout.
bool isOfflineMarketplaceError(Object error) {
  if (error is MarketplaceOfflineException) return true;
  if (error is SocketException || error is TimeoutException) return true;
  if (error is AuthRetryableFetchException) return true;
  if (error.runtimeType.toString() == 'ClientException') return true;

  final text = error.toString().toLowerCase();
  return text.contains('device is offline') ||
      text.contains('you are offline') ||
      text.contains('failed host lookup') ||
      text.contains('network is unreachable') ||
      text.contains('socketexception') ||
      text.contains('clientexception') ||
      text.contains('connection refused') ||
      text.contains('connection reset') ||
      text.contains('connection closed') ||
      text.contains('software caused connection abort') ||
      text.contains('no address associated with hostname') ||
      text.contains('timed out');
}

/// Maps transport, auth, and Postgres errors into calm, plain-language copy.
String friendlyMarketplaceError(
  Object error, {
  String action = 'complete this action',
}) {
  if (isOfflineMarketplaceError(error)) {
    return "You're offline. Connect to the internet to $action.";
  }
  if (error is MarketplaceException) {
    return error.message;
  }
  if (error is PostgrestException) {
    final lower = error.message.trim().toLowerCase();
    if (lower.contains('cannot report your own track')) {
      return 'You cannot report your own track.';
    }
    if (lower.contains('only the track author')) {
      return 'Only the track author can update or unpublish this track.';
    }
    if (lower.contains('hidden or removed')) {
      return 'This track is no longer published.';
    }
    if (lower.contains('not available') || lower.contains('track not found')) {
      return 'This track is no longer available.';
    }
    if (error.code == '22001' || error.code == '23514') {
      return 'Please check your track details and try again.';
    }
    if (error.code == '42501') {
      return 'You do not have permission for this action.';
    }
    return "Couldn't $action right now. Please try again.";
  }
  if (error is AuthException) {
    return "Couldn't verify your session right now. Please try again.";
  }
  return "Couldn't $action right now. Please try again.";
}

/// Escapes PostgREST filter metacharacters (`,`, `(`, `)`, `%`, `_`, `\`)
/// before constructing `.or(...)` `ilike` filters.
String escapePostgrestFilterValue(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final buffer = StringBuffer();
  for (var i = 0; i < trimmed.length; i++) {
    final ch = trimmed[i];
    if (ch == r'\' ||
        ch == '%' ||
        ch == '_' ||
        ch == ',' ||
        ch == '(' ||
        ch == ')') {
      buffer.write(r'\');
    }
    buffer.write(ch);
  }
  return buffer.toString();
}

/// Builds the PostgREST `.or(...)` `ilike` filter string for [rawSearch],
/// returning `null` when empty after trimming.
String? buildPostgrestSearchOrFilter(String rawSearch) {
  final escaped = escapePostgrestFilterValue(rawSearch);
  if (escaped.isEmpty) return null;
  return 'title.ilike.%$escaped%,description.ilike.%$escaped%';
}

/// Transport contract for the Workout Marketplace.
/// Swappable between [SupabaseMarketplaceService],
/// [UnconfiguredMarketplaceService], and [InMemoryMarketplaceService].
abstract class MarketplaceService {
  bool get isConfigured;
  String? get currentUserId;

  Future<String> ensureSignedIn();

  Future<List<MarketplaceTrack>> listTracks([
    MarketplaceQuery query = const MarketplaceQuery(),
  ]);

  Future<MarketplaceTrackDetail?> getTrackDetail(String trackId);

  Future<MarketplacePublishResult> publishTrack({
    required String authorDisplayName,
    required String title,
    String description = '',
    required String trackKind,
    required bool isRepeatingSplit,
    String? setting,
    String? level,
    required int daysPerWeek,
    required int durationWeeks,
    List<String> tags = const [],
    required Map<String, dynamic> payloadJson,
    required int exerciseCount,
    String changelog = 'Initial release',
  });

  Future<MarketplacePublishResult> publishNewVersion({
    required String trackId,
    required String title,
    String description = '',
    required String trackKind,
    required bool isRepeatingSplit,
    String? setting,
    String? level,
    required int daysPerWeek,
    required int durationWeeks,
    List<String> tags = const [],
    required Map<String, dynamic> payloadJson,
    required int exerciseCount,
    String changelog = '',
  });

  Future<void> recordImport({required String trackId, required int version});

  Future<void> reportTrack({
    required String trackId,
    required MarketplaceReportReason reason,
    String details = '',
  });

  Future<void> unpublishTrack(String trackId);
}

/// Graceful fallback when Supabase credentials are not configured in this build.
class UnconfiguredMarketplaceService implements MarketplaceService {
  const UnconfiguredMarketplaceService();

  @override
  bool get isConfigured => false;

  @override
  String? get currentUserId => null;

  @override
  Future<String> ensureSignedIn() =>
      Future.error(const MarketplaceNotConfiguredException());

  @override
  Future<List<MarketplaceTrack>> listTracks([
    MarketplaceQuery query = const MarketplaceQuery(),
  ]) async => const [];

  @override
  Future<MarketplaceTrackDetail?> getTrackDetail(String trackId) async => null;

  @override
  Future<MarketplacePublishResult> publishTrack({
    required String authorDisplayName,
    required String title,
    String description = '',
    required String trackKind,
    required bool isRepeatingSplit,
    String? setting,
    String? level,
    required int daysPerWeek,
    required int durationWeeks,
    List<String> tags = const [],
    required Map<String, dynamic> payloadJson,
    required int exerciseCount,
    String changelog = 'Initial release',
  }) => Future.error(const MarketplaceNotConfiguredException());

  @override
  Future<MarketplacePublishResult> publishNewVersion({
    required String trackId,
    required String title,
    String description = '',
    required String trackKind,
    required bool isRepeatingSplit,
    String? setting,
    String? level,
    required int daysPerWeek,
    required int durationWeeks,
    List<String> tags = const [],
    required Map<String, dynamic> payloadJson,
    required int exerciseCount,
    String changelog = '',
  }) => Future.error(const MarketplaceNotConfiguredException());

  @override
  Future<void> recordImport({
    required String trackId,
    required int version,
  }) => Future.error(const MarketplaceNotConfiguredException());

  @override
  Future<void> reportTrack({
    required String trackId,
    required MarketplaceReportReason reason,
    String details = '',
  }) => Future.error(const MarketplaceNotConfiguredException());

  @override
  Future<void> unpublishTrack(String trackId) =>
      Future.error(const MarketplaceNotConfiguredException());
}

void _validatePublishPayload({
  required String title,
  required Map<String, dynamic> payloadJson,
  required List<String> tags,
}) {
  final trimmedTitle = title.trim();
  if (trimmedTitle.length < 2 || trimmedTitle.length > 80) {
    throw const MarketplaceException(
      'Track title must be between 2 and 80 characters.',
    );
  }
  if (tags.length > 10) {
    throw const MarketplaceException('A track can have at most 10 tags.');
  }
  final weeks = payloadJson['weeks'];
  if (weeks is! List || weeks.isEmpty) {
    throw const MarketplaceException(
      'Track payload must include at least one week.',
    );
  }
  final encodedBytes = utf8.encode(jsonEncode(payloadJson)).length;
  if (encodedBytes > marketplaceMaxPayloadBytes) {
    throw const MarketplaceException(
      'Track size exceeds the 256 KB marketplace limit.',
    );
  }
}

/// Production [MarketplaceService] backed by Supabase Postgres, RLS, and
/// Anonymous Auth. Reuses [SupabaseBootstrap] via [ensureInitialized] /
/// [clientGetter] without calling `Supabase.initialize` directly.
class SupabaseMarketplaceService implements MarketplaceService {
  final Future<SupabaseClient> Function() _ensureInitialized;
  final SupabaseClient? Function()? clientGetter;
  SupabaseClient? _client;

  SupabaseMarketplaceService({
    Future<SupabaseClient> Function()? ensureInitialized,
    this.clientGetter,
    SupabaseClient? client,
  }) : assert(ensureInitialized != null || client != null),
       _client = client,
       _ensureInitialized = ensureInitialized ?? (() async => client!);

  Future<SupabaseClient> _getClient() async {
    final existing = _client ?? clientGetter?.call();
    if (existing != null) {
      _client = existing;
      return existing;
    }
    final initialized = await _ensureInitialized();
    _client = initialized;
    return initialized;
  }

  @override
  bool get isConfigured => true;

  @override
  String? get currentUserId =>
      (_client ?? clientGetter?.call())?.auth.currentUser?.id;

  Future<void> _refreshSessionIfExpired(SupabaseClient client) async {
    final session = client.auth.currentSession;
    if (session != null && session.isExpired) {
      await client.auth.refreshSession();
    }
  }

  @override
  Future<String> ensureSignedIn() async {
    final client = await _getClient();
    final session = client.auth.currentSession;
    final user = client.auth.currentUser;
    if (session != null) {
      if (session.isExpired) {
        final refreshed = await client.auth.refreshSession();
        final refreshedUser = refreshed.user ?? client.auth.currentUser;
        if (refreshedUser != null) return refreshedUser.id;
        throw const MarketplaceException('Could not refresh your session.');
      }
      if (user != null) return user.id;
    }
    if (user != null) return user.id;

    final response = await client.auth.signInAnonymously();
    final anonUser = response.user;
    if (anonUser == null) {
      throw const MarketplaceException('Could not start an anonymous session.');
    }
    return anonUser.id;
  }

  @override
  Future<List<MarketplaceTrack>> listTracks([
    MarketplaceQuery query = const MarketplaceQuery(),
  ]) async {
    final client = await _getClient();
    await _refreshSessionIfExpired(client);

    var filter = client
        .from('marketplace_tracks')
        .select()
        .eq('status', 'published');

    if (query.trackKind != null && query.trackKind!.isNotEmpty) {
      filter = filter.eq('track_kind', query.trackKind!);
    }
    if (query.setting != null && query.setting!.isNotEmpty) {
      if (query.setting == 'gym' || query.setting == 'home') {
        filter = filter.inFilter('setting', [query.setting!, 'both']);
      } else {
        filter = filter.eq('setting', query.setting!);
      }
    }
    if (query.daysPerWeek != null) {
      filter = filter.eq('days_per_week', query.daysPerWeek!);
    }
    if (query.level != null && query.level!.isNotEmpty) {
      filter = filter.eq('level', query.level!);
    }
    final searchOr = buildPostgrestSearchOrFilter(query.search);
    if (searchOr != null) {
      filter = filter.or(searchOr);
    }

    final ordered = switch (query.sort) {
      MarketplaceSort.popular =>
        filter
            .order('import_count', ascending: false)
            .order('updated_at', ascending: false),
      MarketplaceSort.newest =>
        filter
            .order('created_at', ascending: false)
            .order('updated_at', ascending: false),
    };

    final safeLimit = query.limit.clamp(1, 100);
    final safeOffset = query.offset < 0 ? 0 : query.offset;
    final rows = await ordered.range(safeOffset, safeOffset + safeLimit - 1);

    return [
      for (final raw in rows as List<dynamic>)
        MarketplaceTrack.fromJson(Map<String, dynamic>.from(raw as Map)),
    ];
  }

  @override
  Future<MarketplaceTrackDetail?> getTrackDetail(String trackId) async {
    final client = await _getClient();
    await _refreshSessionIfExpired(client);

    final trackRow = await client
        .from('marketplace_tracks')
        .select()
        .eq('id', trackId)
        .maybeSingle();
    if (trackRow == null) return null;

    final track = MarketplaceTrack.fromJson(
      Map<String, dynamic>.from(trackRow),
    );
    final versionRows = await client
        .from('marketplace_track_versions')
        .select()
        .eq('track_id', trackId)
        .order('version', ascending: false);

    final versions = [
      for (final raw in versionRows as List<dynamic>)
        MarketplaceTrackVersion.fromJson(Map<String, dynamic>.from(raw as Map)),
    ];
    if (versions.isEmpty) return null;

    return MarketplaceTrackDetail(
      track: track,
      latestVersion: versions.first,
      versions: versions,
    );
  }

  @override
  Future<MarketplacePublishResult> publishTrack({
    required String authorDisplayName,
    required String title,
    String description = '',
    required String trackKind,
    required bool isRepeatingSplit,
    String? setting,
    String? level,
    required int daysPerWeek,
    required int durationWeeks,
    List<String> tags = const [],
    required Map<String, dynamic> payloadJson,
    required int exerciseCount,
    String changelog = 'Initial release',
  }) async {
    _validatePublishPayload(
      title: title,
      payloadJson: payloadJson,
      tags: tags,
    );
    final client = await _getClient();
    await ensureSignedIn();

    final trimmedAuthor = authorDisplayName.trim();
    final safeAuthor = trimmedAuthor.isEmpty ? 'Athlete' : trimmedAuthor;
    final data = await client.rpc(
      'publish_marketplace_track',
      params: {
        'p_author_display_name': safeAuthor,
        'p_title': title.trim(),
        'p_description': description.trim(),
        'p_track_kind': trackKind,
        'p_is_repeating_split': isRepeatingSplit,
        'p_setting': normalizeMarketplaceSetting(setting),
        'p_level': normalizeMarketplaceLevel(level),
        'p_days_per_week': daysPerWeek.clamp(1, 7),
        'p_duration_weeks': durationWeeks.clamp(1, 52),
        'p_tags': tags.take(10).toList(),
        'p_payload_json': payloadJson,
        'p_exercise_count': exerciseCount < 0 ? 0 : exerciseCount,
        'p_changelog': changelog.trim(),
      },
    );

    final track = MarketplaceTrack.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
    final versionRow = await client
        .from('marketplace_track_versions')
        .select()
        .eq('track_id', track.id)
        .eq('version', track.latestVersion)
        .maybeSingle();

    final version = versionRow != null
        ? MarketplaceTrackVersion.fromJson(
            Map<String, dynamic>.from(versionRow),
          )
        : MarketplaceTrackVersion(
            id: '',
            trackId: track.id,
            version: track.latestVersion,
            changelog: changelog.trim(),
            payloadJson: payloadJson,
            exerciseCount: exerciseCount,
            createdAt: track.updatedAt,
          );
    return MarketplacePublishResult(track: track, version: version);
  }

  @override
  Future<MarketplacePublishResult> publishNewVersion({
    required String trackId,
    required String title,
    String description = '',
    required String trackKind,
    required bool isRepeatingSplit,
    String? setting,
    String? level,
    required int daysPerWeek,
    required int durationWeeks,
    List<String> tags = const [],
    required Map<String, dynamic> payloadJson,
    required int exerciseCount,
    String changelog = '',
  }) async {
    _validatePublishPayload(
      title: title,
      payloadJson: payloadJson,
      tags: tags,
    );
    final client = await _getClient();
    await ensureSignedIn();

    final data = await client.rpc(
      'publish_track_version',
      params: {
        'p_track_id': trackId,
        'p_title': title.trim(),
        'p_description': description.trim(),
        'p_track_kind': trackKind,
        'p_is_repeating_split': isRepeatingSplit,
        'p_setting': normalizeMarketplaceSetting(setting),
        'p_level': normalizeMarketplaceLevel(level),
        'p_days_per_week': daysPerWeek.clamp(1, 7),
        'p_duration_weeks': durationWeeks.clamp(1, 52),
        'p_tags': tags.take(10).toList(),
        'p_payload_json': payloadJson,
        'p_exercise_count': exerciseCount < 0 ? 0 : exerciseCount,
        'p_changelog': changelog.trim(),
      },
    );

    final track = MarketplaceTrack.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
    final versionRow = await client
        .from('marketplace_track_versions')
        .select()
        .eq('track_id', track.id)
        .eq('version', track.latestVersion)
        .maybeSingle();

    final version = versionRow != null
        ? MarketplaceTrackVersion.fromJson(
            Map<String, dynamic>.from(versionRow),
          )
        : MarketplaceTrackVersion(
            id: '',
            trackId: track.id,
            version: track.latestVersion,
            changelog: changelog.trim(),
            payloadJson: payloadJson,
            exerciseCount: exerciseCount,
            createdAt: track.updatedAt,
          );
    return MarketplacePublishResult(track: track, version: version);
  }

  @override
  Future<void> recordImport({
    required String trackId,
    required int version,
  }) async {
    final client = await _getClient();
    await ensureSignedIn();
    await client.rpc(
      'record_track_import',
      params: {'p_track_id': trackId, 'p_version': version},
    );
  }

  @override
  Future<void> reportTrack({
    required String trackId,
    required MarketplaceReportReason reason,
    String details = '',
  }) async {
    final client = await _getClient();
    await ensureSignedIn();
    await client.rpc(
      'report_marketplace_track',
      params: {
        'p_track_id': trackId,
        'p_reason': reason.wireValue,
        'p_details': details.trim(),
      },
    );
  }

  @override
  Future<void> unpublishTrack(String trackId) async {
    final client = await _getClient();
    await ensureSignedIn();
    await client.rpc(
      'unpublish_marketplace_track',
      params: {'p_track_id': trackId},
    );
  }
}

/// Deterministic in-memory [MarketplaceService] for unit and widget tests.
class InMemoryMarketplaceService implements MarketplaceService {
  static const int autoHideReportThreshold = 5;

  String? _userId;
  bool isOffline = false;
  bool failNextNetworkCall = false;
  final DateTime Function() _now;

  final Map<String, MarketplaceTrack> _tracks = {};
  final Map<String, List<MarketplaceTrackVersion>> _versions = {};
  final Map<String, Map<String, int>> _importsByTrack = {};
  final Map<String, Set<String>> _reportsByTrack = {};
  int _idCounter = 1;

  InMemoryMarketplaceService({
    String? initialUserId = 'user-me',
    DateTime Function()? now,
  }) : _userId = initialUserId,
       _now = now ?? (() => DateTime.now().toUtc());

  void switchActiveUser(String? userId) {
    _userId = userId;
  }

  /// Test helper to inspect a track regardless of moderation status.
  MarketplaceTrack? getTrackUnfiltered(String trackId) => _tracks[trackId];

  void _checkOnline() {
    if (isOffline || failNextNetworkCall) {
      failNextNetworkCall = false;
      throw const MarketplaceOfflineException('Device is offline');
    }
  }

  @override
  bool get isConfigured => true;

  @override
  String? get currentUserId => _userId;

  @override
  Future<String> ensureSignedIn() async {
    _checkOnline();
    _userId ??= 'anon-${_idCounter++}';
    return _userId!;
  }

  @override
  Future<List<MarketplaceTrack>> listTracks([
    MarketplaceQuery query = const MarketplaceQuery(),
  ]) async {
    _checkOnline();
    final needle = query.search.trim().toLowerCase();
    final filtered = _tracks.values.where((track) {
      if (track.status != MarketplaceTrackStatus.published) return false;
      if (query.trackKind != null &&
          query.trackKind!.isNotEmpty &&
          track.trackKind != query.trackKind) {
        return false;
      }
      if (query.setting != null && query.setting!.isNotEmpty) {
        if (query.setting == 'gym' || query.setting == 'home') {
          if (track.setting != query.setting && track.setting != 'both') {
            return false;
          }
        } else if (track.setting != query.setting) {
          return false;
        }
      }
      if (query.daysPerWeek != null && track.daysPerWeek != query.daysPerWeek) {
        return false;
      }
      if (query.level != null &&
          query.level!.isNotEmpty &&
          track.level != query.level) {
        return false;
      }
      if (needle.isNotEmpty) {
        final inTitle = track.title.toLowerCase().contains(needle);
        final inDesc = track.description.toLowerCase().contains(needle);
        final inAuthor = track.authorDisplayName.toLowerCase().contains(needle);
        final inTags = track.tags.any((t) => t.toLowerCase().contains(needle));
        if (!inTitle && !inDesc && !inAuthor && !inTags) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      if (query.sort == MarketplaceSort.popular) {
        final imp = b.importCount.compareTo(a.importCount);
        if (imp != 0) return imp;
        return b.updatedAt.compareTo(a.updatedAt);
      }
      final created = b.createdAt.compareTo(a.createdAt);
      if (created != 0) return created;
      return b.updatedAt.compareTo(a.updatedAt);
    });

    final safeOffset = query.offset < 0 ? 0 : query.offset;
    final safeLimit = query.limit < 0 ? 0 : query.limit;
    if (safeOffset >= filtered.length || safeLimit == 0) return const [];
    return filtered.skip(safeOffset).take(safeLimit).toList();
  }

  @override
  Future<MarketplaceTrackDetail?> getTrackDetail(String trackId) async {
    _checkOnline();
    final track = _tracks[trackId];
    if (track == null) return null;
    if (track.status != MarketplaceTrackStatus.published &&
        track.authorId != _userId) {
      return null;
    }
    final versions = [...(_versions[trackId] ?? const <MarketplaceTrackVersion>[])]
      ..sort((a, b) => b.version.compareTo(a.version));
    if (versions.isEmpty) return null;
    return MarketplaceTrackDetail(
      track: track,
      latestVersion: versions.first,
      versions: versions,
    );
  }

  @override
  Future<MarketplacePublishResult> publishTrack({
    required String authorDisplayName,
    required String title,
    String description = '',
    required String trackKind,
    required bool isRepeatingSplit,
    String? setting,
    String? level,
    required int daysPerWeek,
    required int durationWeeks,
    List<String> tags = const [],
    required Map<String, dynamic> payloadJson,
    required int exerciseCount,
    String changelog = 'Initial release',
  }) async {
    final uid = await ensureSignedIn();
    _validatePublishPayload(
      title: title,
      payloadJson: payloadJson,
      tags: tags,
    );

    final trimmedAuthor = authorDisplayName.trim();
    if (trimmedAuthor.isEmpty || trimmedAuthor.length > 40) {
      throw const MarketplaceException(
        'Author display name must be between 1 and 40 characters.',
      );
    }

    final now = _now();
    final trackId = 'mp-track-${_idCounter++}';
    final track = MarketplaceTrack(
      id: trackId,
      authorId: uid,
      authorDisplayName: trimmedAuthor,
      title: title.trim(),
      description: description.trim(),
      trackKind: trackKind == 'split' ? 'split' : 'program',
      isRepeatingSplit: isRepeatingSplit,
      setting: normalizeMarketplaceSetting(setting),
      level: normalizeMarketplaceLevel(level),
      daysPerWeek: daysPerWeek.clamp(1, 7),
      durationWeeks: durationWeeks.clamp(1, 52),
      tags: tags.take(10).map((t) => t.trim()).where((t) => t.isNotEmpty).toList(),
      latestVersion: 1,
      importCount: 0,
      reportCount: 0,
      status: MarketplaceTrackStatus.published,
      createdAt: now,
      updatedAt: now,
    );
    final version = MarketplaceTrackVersion(
      id: 'mp-ver-${_idCounter++}',
      trackId: trackId,
      version: 1,
      changelog: changelog.trim(),
      payloadJson: Map<String, dynamic>.from(payloadJson),
      exerciseCount: exerciseCount < 0 ? 0 : exerciseCount,
      createdAt: now,
    );

    _tracks[trackId] = track;
    _versions[trackId] = [version];
    return MarketplacePublishResult(track: track, version: version);
  }

  @override
  Future<MarketplacePublishResult> publishNewVersion({
    required String trackId,
    required String title,
    String description = '',
    required String trackKind,
    required bool isRepeatingSplit,
    String? setting,
    String? level,
    required int daysPerWeek,
    required int durationWeeks,
    List<String> tags = const [],
    required Map<String, dynamic> payloadJson,
    required int exerciseCount,
    String changelog = '',
  }) async {
    final uid = await ensureSignedIn();
    _validatePublishPayload(
      title: title,
      payloadJson: payloadJson,
      tags: tags,
    );

    final existing = _tracks[trackId];
    if (existing == null) {
      throw const MarketplaceException('Track not found.');
    }
    if (existing.authorId != uid) {
      throw const MarketplaceException(
        'Only the track author can publish a new version.',
      );
    }
    if (existing.status != MarketplaceTrackStatus.published) {
      throw const MarketplaceException(
        'Cannot publish a new version of a hidden or removed track.',
      );
    }

    final now = _now();
    final nextVersion = existing.latestVersion + 1;
    final updated = existing.copyWith(
      title: title.trim(),
      description: description.trim(),
      trackKind: trackKind == 'split' ? 'split' : 'program',
      isRepeatingSplit: isRepeatingSplit,
      setting: normalizeMarketplaceSetting(setting),
      clearSetting: normalizeMarketplaceSetting(setting) == null,
      level: normalizeMarketplaceLevel(level),
      clearLevel: normalizeMarketplaceLevel(level) == null,
      daysPerWeek: daysPerWeek.clamp(1, 7),
      durationWeeks: durationWeeks.clamp(1, 52),
      tags: tags.take(10).map((t) => t.trim()).where((t) => t.isNotEmpty).toList(),
      latestVersion: nextVersion,
      updatedAt: now,
    );
    final version = MarketplaceTrackVersion(
      id: 'mp-ver-${_idCounter++}',
      trackId: trackId,
      version: nextVersion,
      changelog: changelog.trim(),
      payloadJson: Map<String, dynamic>.from(payloadJson),
      exerciseCount: exerciseCount < 0 ? 0 : exerciseCount,
      createdAt: now,
    );

    _tracks[trackId] = updated;
    (_versions[trackId] ??= []).add(version);
    return MarketplacePublishResult(track: updated, version: version);
  }

  @override
  Future<void> recordImport({
    required String trackId,
    required int version,
  }) async {
    final uid = await ensureSignedIn();
    final existing = _tracks[trackId];
    if (existing == null || existing.status != MarketplaceTrackStatus.published) {
      throw const MarketplaceException('Track is not available for import.');
    }
    final trackImports = _importsByTrack[trackId] ??= {};
    final isFirstImport = !trackImports.containsKey(uid);
    final prevVersion = trackImports[uid] ?? 0;
    trackImports[uid] = version > prevVersion ? version : prevVersion;

    if (isFirstImport) {
      _tracks[trackId] = existing.copyWith(importCount: existing.importCount + 1);
    }
  }

  @override
  Future<void> reportTrack({
    required String trackId,
    required MarketplaceReportReason reason,
    String details = '',
  }) async {
    final uid = await ensureSignedIn();
    final existing = _tracks[trackId];
    if (existing == null || existing.status != MarketplaceTrackStatus.published) {
      throw const MarketplaceException('Track is not available.');
    }
    if (existing.authorId == uid) {
      throw const MarketplaceException('You cannot report your own track.');
    }

    final reporters = _reportsByTrack[trackId] ??= {};
    final added = reporters.add(uid);
    if (added) {
      final nextCount = existing.reportCount + 1;
      _tracks[trackId] = existing.copyWith(
        reportCount: nextCount,
        status: nextCount >= autoHideReportThreshold
            ? MarketplaceTrackStatus.hidden
            : existing.status,
        updatedAt: _now(),
      );
    }
  }

  @override
  Future<void> unpublishTrack(String trackId) async {
    final uid = await ensureSignedIn();
    final existing = _tracks[trackId];
    if (existing == null) {
      throw const MarketplaceException('Track not found.');
    }
    if (existing.authorId != uid) {
      throw const MarketplaceException(
        'Only the track author can unpublish this track.',
      );
    }
    _tracks[trackId] = existing.copyWith(
      status: MarketplaceTrackStatus.removed,
      updatedAt: _now(),
    );
  }
}
