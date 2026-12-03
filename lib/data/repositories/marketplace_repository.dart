import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/marketplace_service.dart';
import '../database/app_database.dart';
import '../models/marketplace_model.dart';
import '../models/program_model.dart';
import 'crew_cache_repository.dart';
import 'program_repository.dart';

/// Unified repository for Prebuilt Catalog (4 programs + 8 splits),
/// Community Marketplace discovery/import/publish/moderation, and offline
/// `MarketplaceCache` persistence.
class MarketplaceRepository {
  static const reportedTrackIdsPrefKey = 'marketplace_reported_track_ids';
  static const _latestCommunityCacheKey = 'community:latest';

  static String _detailCacheKey(String trackId) => 'detail:$trackId';

  final ProgramRepository programRepository;
  final MarketplaceService marketplaceService;
  final AppDatabase db;
  final Future<SharedPreferences?> Function() _prefsProvider;
  final DateTime Function() _now;

  MarketplaceRepository({
    required this.programRepository,
    required this.marketplaceService,
    required this.db,
    Future<SharedPreferences?> Function()? prefsProvider,
    DateTime Function()? now,
  }) : _prefsProvider = prefsProvider ?? safeSharedPreferences,
       _now = now ?? DateTime.now;

  bool get isRemoteConfigured => marketplaceService.isConfigured;
  String? get currentUserId => marketplaceService.currentUserId;

  // ---------------------------------------------------------------------------
  // Prebuilt Catalog (Bundled Programs + Bundled Splits)
  // ---------------------------------------------------------------------------

  Future<List<ProgramModel>> getPrebuiltCatalog([
    MarketplaceQuery query = const MarketplaceQuery(),
  ]) async {
    final results = await Future.wait([
      programRepository.getBundledCatalogPrograms(),
      programRepository.getBundledCatalogSplits(),
    ]);
    final all = [...results[0], ...results[1]];
    final needle = query.search.trim().toLowerCase();

    return all.where((track) {
      final kind = track.isSplit ? 'split' : 'program';
      if (query.trackKind != null &&
          query.trackKind!.isNotEmpty &&
          kind != query.trackKind) {
        return false;
      }
      if (query.setting != null && query.setting!.isNotEmpty) {
        final trackSetting = normalizeMarketplaceSetting(track.setting);
        if (query.setting == 'gym' || query.setting == 'home') {
          if (trackSetting != query.setting && trackSetting != 'both') {
            return false;
          }
        } else if (trackSetting != query.setting) {
          return false;
        }
      }
      if (query.daysPerWeek != null) {
        final trackDays =
            track.daysPerWeek ??
            (track.weeks.isNotEmpty ? track.weeks.first.trainingDays.length : 0);
        if (trackDays != query.daysPerWeek) return false;
      }
      if (query.level != null && query.level!.isNotEmpty) {
        final normalizedLevel = normalizeMarketplaceLevel(track.level);
        if (normalizedLevel != query.level) return false;
      }
      if (needle.isNotEmpty) {
        final haystacks = [
          track.programName,
          track.description ?? '',
          track.schedule ?? '',
          track.setting ?? '',
          track.level ?? '',
        ];
        final matches = haystacks.any(
          (text) => text.toLowerCase().contains(needle),
        );
        if (!matches) return false;
      }
      return true;
    }).toList();
  }

  Future<ProgramModel> enrollPrebuiltTrack(String programId) {
    return programRepository.enrollBundledTrack(programId);
  }

  // ---------------------------------------------------------------------------
  // Local Reported / Hidden Track Filter
  // ---------------------------------------------------------------------------

  Future<Set<String>> getLocallyReportedTrackIds() async {
    final prefs = await _prefsProvider();
    final list = prefs?.getStringList(reportedTrackIdsPrefKey);
    if (list == null || list.isEmpty) return const {};
    return list.where((id) => id.trim().isNotEmpty).toSet();
  }

  Future<void> hideReportedTrackLocally(String trackId) async {
    final prefs = await _prefsProvider();
    if (prefs == null) return;
    final current = (prefs.getStringList(reportedTrackIdsPrefKey) ?? const [])
        .toSet();
    if (current.add(trackId)) {
      await prefs.setStringList(reportedTrackIdsPrefKey, current.toList());
    }
  }

  // ---------------------------------------------------------------------------
  // Community Discovery & Offline Cache
  // ---------------------------------------------------------------------------

  Future<MarketplaceFeedResult> listCommunityTracks([
    MarketplaceQuery query = const MarketplaceQuery(),
  ]) async {
    final hiddenIds = await getLocallyReportedTrackIds();

    if (!marketplaceService.isConfigured) {
      return _loadCachedFeed(query: query, hiddenIds: hiddenIds);
    }

    try {
      final remote = await marketplaceService.listTracks(query);
      await _saveCachedList(query.cacheKey, remote);
      if (!query.hasActiveFilters &&
          query.offset == 0 &&
          query.sort == MarketplaceSort.popular) {
        await _saveCachedList(_latestCommunityCacheKey, remote);
      }
      final visible = [
        for (final track in remote)
          if (!hiddenIds.contains(track.id)) track,
      ];
      return MarketplaceFeedResult(tracks: visible, isFromCache: false);
    } catch (error) {
      return _loadCachedFeed(
        query: query,
        hiddenIds: hiddenIds,
        errorMessage: friendlyMarketplaceError(
          error,
          action: 'load community tracks',
        ),
      );
    }
  }

  Future<MarketplaceDetailResult> getTrackDetail(String trackId) async {
    if (!marketplaceService.isConfigured) {
      return _loadCachedDetail(trackId);
    }

    try {
      final detail = await marketplaceService.getTrackDetail(trackId);
      if (detail != null) {
        await _putCacheJson(_detailCacheKey(trackId), detail.toJson());
      }
      return MarketplaceDetailResult(detail: detail, isFromCache: false);
    } catch (error) {
      return _loadCachedDetail(
        trackId,
        errorMessage: friendlyMarketplaceError(
          error,
          action: 'load track details',
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Import & Update
  // ---------------------------------------------------------------------------

  /// Parses and validates an imported Marketplace [detail] payload before
  /// writing to local SQLite.
  ProgramModel parseAndValidatePayload(
    MarketplaceTrackDetail detail, {
    required String localProgramId,
  }) {
    final raw = Map<String, dynamic>.from(detail.latestVersion.payloadJson);
    final rawId = raw['programId'];
    if (rawId is! String || rawId.trim().isEmpty) {
      raw['programId'] = localProgramId;
    }

    final ProgramModel parsed;
    try {
      parsed = ProgramModel.fromJson(raw);
    } catch (error) {
      throw MarketplaceException(
        'This marketplace track has an invalid workout payload ($error).',
      );
    }

    final prepared = parsed.copyWith(
      programId: localProgramId,
      programName: parsed.programName.trim().isEmpty
          ? detail.track.title
          : parsed.programName,
      trackKind: detail.track.trackKind,
      isRepeatingSplit: detail.track.isRepeatingSplit,
      setting: parsed.setting ?? detail.track.setting,
      level: parsed.level ?? detail.track.level,
      daysPerWeek: parsed.daysPerWeek ?? detail.track.daysPerWeek,
      description: parsed.description ?? detail.track.description,
    );

    final errors = prepared.validateTrack();
    if (errors.isNotEmpty) {
      throw MarketplaceException(
        'Invalid marketplace track: ${errors.join('; ')}',
      );
    }
    return prepared;
  }

  /// Imports a Marketplace track into local SQLite `programs` first, then
  /// records import telemetry best-effort (never blocking local import when
  /// offline or unconfigured).
  Future<ProgramModel> importMarketplaceTrack(
    MarketplaceTrackDetail detail, {
    String? localProgramId,
  }) async {
    final resolvedLocalId =
        localProgramId ?? await _resolveLocalIdForMarketplaceTrack(detail.track.id);
    final validated = parseAndValidatePayload(
      detail,
      localProgramId: resolvedLocalId,
    );

    final saved = await programRepository.saveMarketplaceTrack(
      validated,
      marketplaceTrackId: detail.track.id,
      marketplaceVersion: detail.latestVersion.version,
      authorUserId: detail.track.authorId,
    );

    if (marketplaceService.isConfigured) {
      try {
        await marketplaceService.recordImport(
          trackId: detail.track.id,
          version: detail.latestVersion.version,
        );
      } catch (_) {
        // Best-effort telemetry; never block local enrollment offline.
      }
    }

    return saved;
  }

  /// Updates an already-imported marketplace track to the latest version
  /// without modifying historical `WorkoutSessions`.
  Future<ProgramModel> updateImportedTrack(
    String localProgramId, {
    MarketplaceTrackDetail? detail,
  }) async {
    final existing = await programRepository.getSavedTrackById(localProgramId);
    if (existing == null) {
      throw const MarketplaceException('Local track not found.');
    }
    final marketplaceTrackId = existing.marketplaceTrackId;
    if (marketplaceTrackId == null || marketplaceTrackId.isEmpty) {
      throw const MarketplaceException(
        'This track is not linked to a marketplace listing.',
      );
    }

    final resolvedDetail =
        detail ?? await marketplaceService.getTrackDetail(marketplaceTrackId);
    if (resolvedDetail == null) {
      throw const MarketplaceException(
        'Could not load the latest version from the marketplace.',
      );
    }

    final validated = parseAndValidatePayload(
      resolvedDetail,
      localProgramId: existing.programId,
    );

    final saved = await programRepository.saveMarketplaceTrack(
      validated,
      marketplaceTrackId: resolvedDetail.track.id,
      marketplaceVersion: resolvedDetail.latestVersion.version,
      authorUserId: resolvedDetail.track.authorId,
    );

    if (marketplaceService.isConfigured) {
      try {
        await marketplaceService.recordImport(
          trackId: resolvedDetail.track.id,
          version: resolvedDetail.latestVersion.version,
        );
      } catch (_) {
        // Best-effort telemetry.
      }
    }

    return saved;
  }

  // ---------------------------------------------------------------------------
  // Publish, Version Bump, Report & Unpublish
  // ---------------------------------------------------------------------------

  Future<({ProgramModel localTrack, MarketplacePublishResult remoteResult})>
  publishCustomTrack({
    required String localProgramId,
    required String authorDisplayName,
    String? title,
    String? description,
    List<String> tags = const [],
    String changelog = 'Initial release',
  }) async {
    final local = await programRepository.getSavedTrackById(localProgramId);
    if (local == null) {
      throw const MarketplaceException('Track not found.');
    }
    if (local.sourceType != 'custom') {
      throw const MarketplaceException(
        'Only custom tracks can be published to the marketplace.',
      );
    }
    final errors = local.validateTrack();
    if (errors.isNotEmpty) {
      throw MarketplaceException(errors.first);
    }

    final effectiveTitle = (title ?? local.programName).trim();
    final effectiveDesc = (description ?? local.description ?? '').trim();
    final trackKind = (local.isRepeatingSplit || local.isSplit)
        ? 'split'
        : 'program';
    final setting = normalizeMarketplaceSetting(local.setting);
    final level = normalizeMarketplaceLevel(local.level);
    final daysPerWeek =
        (local.daysPerWeek ??
                (local.weeks.isNotEmpty ? local.weeks.first.trainingDays.length : 1))
            .clamp(1, 7);
    final durationWeeks = (local.isRepeatingSplit ? 1 : local.weeks.length)
        .clamp(1, 52);
    final payloadJson = local.toJson();
    final exerciseCount = countTrackExercises(local);

    final result = await marketplaceService.publishTrack(
      authorDisplayName: authorDisplayName,
      title: effectiveTitle,
      description: effectiveDesc,
      trackKind: trackKind,
      isRepeatingSplit: local.isRepeatingSplit,
      setting: setting,
      level: level,
      daysPerWeek: daysPerWeek,
      durationWeeks: durationWeeks,
      tags: tags,
      payloadJson: payloadJson,
      exerciseCount: exerciseCount,
      changelog: changelog,
    );

    final updatedLocal = local.copyWith(
      sourceType: 'custom',
      marketplaceTrackId: result.track.id,
      marketplaceVersion: result.track.latestVersion,
      authorUserId: result.track.authorId,
    );
    await programRepository.saveProgram(
      updatedLocal,
      jsonEncode(updatedLocal.toJson()),
      isEnrolled: true,
    );

    return (localTrack: updatedLocal, remoteResult: result);
  }

  Future<({ProgramModel localTrack, MarketplacePublishResult remoteResult})>
  publishNewVersion({
    required String localProgramId,
    String? title,
    String? description,
    List<String> tags = const [],
    String changelog = '',
  }) async {
    final local = await programRepository.getSavedTrackById(localProgramId);
    if (local == null) {
      throw const MarketplaceException('Track not found.');
    }
    if (local.sourceType != 'custom') {
      throw const MarketplaceException(
        'Only custom tracks can publish marketplace updates.',
      );
    }
    final marketplaceTrackId = local.marketplaceTrackId;
    if (marketplaceTrackId == null || marketplaceTrackId.isEmpty) {
      throw const MarketplaceException(
        'Publish this track to the marketplace before publishing an update.',
      );
    }

    final currentUid =
        marketplaceService.currentUserId ??
        await marketplaceService.ensureSignedIn();
    if (local.authorUserId != null && local.authorUserId != currentUid) {
      throw const MarketplaceException(
        'Only the original author can publish updates to this track.',
      );
    }

    final errors = local.validateTrack();
    if (errors.isNotEmpty) {
      throw MarketplaceException(errors.first);
    }

    final effectiveTitle = (title ?? local.programName).trim();
    final effectiveDesc = (description ?? local.description ?? '').trim();
    final trackKind = (local.isRepeatingSplit || local.isSplit)
        ? 'split'
        : 'program';
    final setting = normalizeMarketplaceSetting(local.setting);
    final level = normalizeMarketplaceLevel(local.level);
    final daysPerWeek =
        (local.daysPerWeek ??
                (local.weeks.isNotEmpty ? local.weeks.first.trainingDays.length : 1))
            .clamp(1, 7);
    final durationWeeks = (local.isRepeatingSplit ? 1 : local.weeks.length)
        .clamp(1, 52);

    final result = await marketplaceService.publishNewVersion(
      trackId: marketplaceTrackId,
      title: effectiveTitle,
      description: effectiveDesc,
      trackKind: trackKind,
      isRepeatingSplit: local.isRepeatingSplit,
      setting: setting,
      level: level,
      daysPerWeek: daysPerWeek,
      durationWeeks: durationWeeks,
      tags: tags,
      payloadJson: local.toJson(),
      exerciseCount: countTrackExercises(local),
      changelog: changelog,
    );

    final updatedLocal = local.copyWith(
      sourceType: 'custom',
      marketplaceTrackId: result.track.id,
      marketplaceVersion: result.track.latestVersion,
      authorUserId: result.track.authorId,
    );
    await programRepository.saveProgram(
      updatedLocal,
      jsonEncode(updatedLocal.toJson()),
      isEnrolled: true,
    );

    return (localTrack: updatedLocal, remoteResult: result);
  }

  Future<void> reportTrack({
    required String trackId,
    required MarketplaceReportReason reason,
    String details = '',
  }) async {
    await marketplaceService.reportTrack(
      trackId: trackId,
      reason: reason,
      details: details,
    );
    await hideReportedTrackLocally(trackId);
  }

  Future<void> unpublishTrack({
    required String marketplaceTrackId,
    String? localProgramId,
  }) async {
    await marketplaceService.unpublishTrack(marketplaceTrackId);
    final targetId =
        localProgramId ??
        await _findCustomProgramIdForMarketplaceTrack(marketplaceTrackId);
    if (targetId != null) {
      final local = await programRepository.getSavedTrackById(targetId);
      if (local != null && local.sourceType == 'custom') {
        final cleared = local.copyWith(clearMarketplace: true);
        await programRepository.saveProgram(
          cleared,
          jsonEncode(cleared.toJson()),
          isEnrolled: true,
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Private Helpers
  // ---------------------------------------------------------------------------

  Future<String> _resolveLocalIdForMarketplaceTrack(
    String marketplaceTrackId,
  ) async {
    final saved = await programRepository.getSavedTracks();
    for (final track in saved) {
      if (track.sourceType == 'marketplace' &&
          track.marketplaceTrackId == marketplaceTrackId) {
        return track.programId;
      }
    }
    return 'mp-$marketplaceTrackId';
  }

  Future<String?> _findCustomProgramIdForMarketplaceTrack(
    String marketplaceTrackId,
  ) async {
    final saved = await programRepository.getSavedTracks();
    for (final track in saved) {
      if (track.sourceType == 'custom' &&
          track.marketplaceTrackId == marketplaceTrackId) {
        return track.programId;
      }
    }
    return null;
  }

  Future<MarketplaceFeedResult> _loadCachedFeed({
    required MarketplaceQuery query,
    required Set<String> hiddenIds,
    String? errorMessage,
  }) async {
    final exactRow = await _getCacheRow(query.cacheKey);
    if (exactRow != null) {
      final parsed = _decodeTrackList(exactRow.jsonData);
      final visible = [
        for (final t in parsed)
          if (!hiddenIds.contains(t.id)) t,
      ];
      return MarketplaceFeedResult(
        tracks: visible,
        isFromCache: true,
        cachedAt: exactRow.updatedAt,
        errorMessage: errorMessage,
      );
    }

    final fallbackRow = await _getCacheRow(_latestCommunityCacheKey);
    if (fallbackRow != null) {
      final parsed = _decodeTrackList(fallbackRow.jsonData);
      final filtered = _applyQueryInMemory(parsed, query, hiddenIds);
      return MarketplaceFeedResult(
        tracks: filtered,
        isFromCache: true,
        cachedAt: fallbackRow.updatedAt,
        errorMessage: errorMessage,
      );
    }

    return MarketplaceFeedResult(
      tracks: const [],
      isFromCache: false,
      errorMessage: errorMessage,
    );
  }

  Future<MarketplaceDetailResult> _loadCachedDetail(
    String trackId, {
    String? errorMessage,
  }) async {
    final row = await _getCacheRow(_detailCacheKey(trackId));
    if (row == null) {
      return MarketplaceDetailResult(
        detail: null,
        isFromCache: false,
        errorMessage: errorMessage,
      );
    }
    try {
      final decoded = jsonDecode(row.jsonData) as Map<String, dynamic>;
      return MarketplaceDetailResult(
        detail: MarketplaceTrackDetail.fromJson(decoded),
        isFromCache: true,
        cachedAt: row.updatedAt,
        errorMessage: errorMessage,
      );
    } catch (_) {
      return MarketplaceDetailResult(
        detail: null,
        isFromCache: false,
        errorMessage: errorMessage,
      );
    }
  }

  List<MarketplaceTrack> _applyQueryInMemory(
    List<MarketplaceTrack> tracks,
    MarketplaceQuery query,
    Set<String> hiddenIds,
  ) {
    final needle = query.search.trim().toLowerCase();
    final filtered = tracks.where((t) {
      if (hiddenIds.contains(t.id)) return false;
      if (!t.isPublished) return false;
      if (query.trackKind != null &&
          query.trackKind!.isNotEmpty &&
          t.trackKind != query.trackKind) {
        return false;
      }
      if (query.setting != null && query.setting!.isNotEmpty) {
        if (query.setting == 'gym' || query.setting == 'home') {
          if (t.setting != query.setting && t.setting != 'both') return false;
        } else if (t.setting != query.setting) {
          return false;
        }
      }
      if (query.daysPerWeek != null && t.daysPerWeek != query.daysPerWeek) {
        return false;
      }
      if (query.level != null &&
          query.level!.isNotEmpty &&
          t.level != query.level) {
        return false;
      }
      if (needle.isNotEmpty) {
        final matches =
            t.title.toLowerCase().contains(needle) ||
            t.description.toLowerCase().contains(needle) ||
            t.authorDisplayName.toLowerCase().contains(needle) ||
            t.tags.any((tag) => tag.toLowerCase().contains(needle));
        if (!matches) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      if (query.sort == MarketplaceSort.popular) {
        final imp = b.importCount.compareTo(a.importCount);
        if (imp != 0) return imp;
        return b.updatedAt.compareTo(a.updatedAt);
      }
      return b.createdAt.compareTo(a.createdAt);
    });

    final offset = query.offset < 0 ? 0 : query.offset;
    final limit = query.limit < 0 ? 0 : query.limit;
    if (offset >= filtered.length || limit == 0) return const [];
    return filtered.skip(offset).take(limit).toList();
  }

  List<MarketplaceTrack> _decodeTrackList(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson) as List<dynamic>;
      return [
        for (final item in decoded)
          MarketplaceTrack.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveCachedList(String key, List<MarketplaceTrack> tracks) {
    return _putCacheJson(key, [for (final t in tracks) t.toJson()]);
  }

  Future<MarketplaceCacheData?> _getCacheRow(String key) {
    return (db.select(
      db.marketplaceCache,
    )..where((t) => t.cacheKey.equals(key))).getSingleOrNull();
  }

  Future<void> _putCacheJson(String key, Object data) {
    return db
        .into(db.marketplaceCache)
        .insertOnConflictUpdate(
          MarketplaceCacheCompanion(
            cacheKey: Value(key),
            jsonData: Value(jsonEncode(data)),
            updatedAt: Value(_now()),
          ),
        );
  }
}
