import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/marketplace_model.dart';
import '../../data/models/program_model.dart';
import '../../data/repositories/marketplace_repository.dart';
import '../../main.dart';
import '../program/program_providers.dart';

/// Selected segment on [CatalogScreen]: `0` = Prebuilt, `1` = Community.
class CatalogSegmentNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) {
    final clamped = index.clamp(0, 1);
    if (state != clamped) state = clamped;
  }
}

final catalogSegmentProvider =
    NotifierProvider<CatalogSegmentNotifier, int>(CatalogSegmentNotifier.new);

/// Shared search, filter, and sort parameters for Catalog & Marketplace.
class CatalogQueryNotifier extends Notifier<MarketplaceQuery> {
  @override
  MarketplaceQuery build() => const MarketplaceQuery(limit: 20, offset: 0);

  void setSearch(String search) {
    if (state.search == search) return;
    state = state.copyWith(search: search, offset: 0);
  }

  void setTrackKind(String? trackKind) {
    if (state.trackKind == trackKind) return;
    state = trackKind == null
        ? state.copyWith(clearTrackKind: true, offset: 0)
        : state.copyWith(trackKind: trackKind, offset: 0);
  }

  void setSetting(String? setting) {
    if (state.setting == setting) return;
    state = setting == null
        ? state.copyWith(clearSetting: true, offset: 0)
        : state.copyWith(setting: setting, offset: 0);
  }

  void setDaysPerWeek(int? days) {
    if (state.daysPerWeek == days) return;
    state = days == null
        ? state.copyWith(clearDaysPerWeek: true, offset: 0)
        : state.copyWith(daysPerWeek: days, offset: 0);
  }

  void setLevel(String? level) {
    if (state.level == level) return;
    state = level == null
        ? state.copyWith(clearLevel: true, offset: 0)
        : state.copyWith(level: level, offset: 0);
  }

  void setSort(MarketplaceSort sort) {
    if (state.sort == sort) return;
    state = state.copyWith(sort: sort, offset: 0);
  }

  void resetFilters() {
    state = MarketplaceQuery(
      sort: state.sort,
      limit: state.limit,
      offset: 0,
    );
  }
}

final catalogQueryProvider =
    NotifierProvider<CatalogQueryNotifier, MarketplaceQuery>(
      CatalogQueryNotifier.new,
    );

/// All 4 bundled programs + all 8 bundled splits, read-only from assets.
final bundledCatalogTracksProvider = FutureProvider<List<ProgramModel>>((
  ref,
) async {
  final repo = ref.watch(programRepositoryProvider);
  final results = await Future.wait([
    repo.getBundledCatalogPrograms(),
    repo.getBundledCatalogSplits(),
  ]);
  return [...results[0], ...results[1]];
});

/// Filters bundled prebuilt tracks in-memory against [query].
List<ProgramModel> filterPrebuiltCatalog(
  List<ProgramModel> tracks,
  MarketplaceQuery query,
) {
  final needle = query.search.trim().toLowerCase();
  return tracks.where((track) {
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
        kind,
      ];
      final matches = haystacks.any(
        (text) => text.toLowerCase().contains(needle),
      );
      if (!matches) return false;
    }
    return true;
  }).toList();
}

/// Locally enrolled/saved tracks in SQLite (`isEnrolled == true`).
final savedCatalogTracksProvider = FutureProvider<List<ProgramModel>>((ref) {
  return ref.watch(programRepositoryProvider).getSavedTracks();
});

/// IDs of community tracks hidden locally by the user after reporting.
final locallyReportedTrackIdsProvider = FutureProvider<Set<String>>((ref) {
  return ref.watch(marketplaceRepositoryProvider).getLocallyReportedTrackIds();
});

/// Finds the locally enrolled track matching a catalog entry, if any.
/// For `'community'`, prefers an imported track (`sourceType == 'marketplace'`)
/// over a published custom track authored by the user.
ProgramModel? findLocalMatchForCatalogTrack(
  List<ProgramModel> savedTracks, {
  required String source,
  required String trackId,
}) {
  if (source == 'prebuilt') {
    for (final track in savedTracks) {
      if (track.programId == trackId) return track;
    }
    return null;
  }

  ProgramModel? authorCustomMatch;
  for (final track in savedTracks) {
    if (track.marketplaceTrackId != trackId) continue;
    if (track.sourceType == 'marketplace') return track;
    authorCustomMatch ??= track;
  }
  return authorCustomMatch;
}

class CommunityTracksState {
  final List<MarketplaceTrack> tracks;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final bool isFromCache;
  final DateTime? cachedAt;
  final String? errorMessage;
  final bool isConfigured;

  const CommunityTracksState({
    this.tracks = const [],
    this.isLoading = true,
    this.isLoadingMore = false,
    this.hasMore = false,
    this.isFromCache = false,
    this.cachedAt,
    this.errorMessage,
    this.isConfigured = false,
  });

  CommunityTracksState copyWith({
    List<MarketplaceTrack>? tracks,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    bool? isFromCache,
    DateTime? cachedAt,
    bool clearCachedAt = false,
    String? errorMessage,
    bool clearError = false,
    bool? isConfigured,
  }) => CommunityTracksState(
    tracks: tracks ?? this.tracks,
    isLoading: isLoading ?? this.isLoading,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    hasMore: hasMore ?? this.hasMore,
    isFromCache: isFromCache ?? this.isFromCache,
    cachedAt: clearCachedAt ? null : (cachedAt ?? this.cachedAt),
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    isConfigured: isConfigured ?? this.isConfigured,
  );
}

class CommunityTracksNotifier extends Notifier<CommunityTracksState> {
  int _epoch = 0;

  @override
  CommunityTracksState build() {
    final query = ref.watch(catalogQueryProvider);
    final repo = ref.watch(marketplaceRepositoryProvider);
    final requestEpoch = ++_epoch;
    Future.microtask(() => _loadInitial(query, repo, requestEpoch));
    return CommunityTracksState(
      isLoading: true,
      isConfigured: repo.isRemoteConfigured,
    );
  }

  Future<void> _loadInitial(
    MarketplaceQuery query,
    MarketplaceRepository repo,
    int requestEpoch,
  ) async {
    final firstQuery = query.copyWith(offset: 0);
    final result = await repo.listCommunityTracks(firstQuery);
    if (!ref.mounted || requestEpoch != _epoch) return;

    state = CommunityTracksState(
      tracks: result.tracks,
      isLoading: false,
      isLoadingMore: false,
      hasMore:
          repo.isRemoteConfigured &&
          !result.isFromCache &&
          result.tracks.length >= firstQuery.limit,
      isFromCache: result.isFromCache,
      cachedAt: result.cachedAt,
      errorMessage: result.errorMessage,
      isConfigured: repo.isRemoteConfigured,
    );
  }

  Future<void> refresh() async {
    final query = ref.read(catalogQueryProvider);
    final repo = ref.read(marketplaceRepositoryProvider);
    final requestEpoch = ++_epoch;
    state = state.copyWith(
      isLoading: state.tracks.isEmpty,
      isLoadingMore: false,
      clearError: true,
    );
    await _loadInitial(query, repo, requestEpoch);
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    final repo = ref.read(marketplaceRepositoryProvider);
    final query = ref.read(catalogQueryProvider).copyWith(
      offset: state.tracks.length,
    );
    final requestEpoch = _epoch;
    state = state.copyWith(isLoadingMore: true, clearError: true);

    final result = await repo.listCommunityTracks(query);
    if (!ref.mounted || requestEpoch != _epoch) return;

    final existingIds = {for (final t in state.tracks) t.id};
    final merged = [
      ...state.tracks,
      for (final t in result.tracks)
        if (!existingIds.contains(t.id)) t,
    ];
    state = state.copyWith(
      tracks: merged,
      isLoadingMore: false,
      hasMore:
          repo.isRemoteConfigured &&
          !result.isFromCache &&
          result.tracks.length >= query.limit,
      isFromCache: result.isFromCache || state.isFromCache,
      cachedAt: result.cachedAt ?? state.cachedAt,
      errorMessage: result.errorMessage,
    );
  }

  void hideTrackLocally(String trackId) {
    if (!ref.mounted) return;
    state = state.copyWith(
      tracks: [
        for (final t in state.tracks)
          if (t.id != trackId) t,
      ],
    );
  }
}

final communityTracksProvider =
    NotifierProvider<CommunityTracksNotifier, CommunityTracksState>(
      CommunityTracksNotifier.new,
    );

typedef CatalogTrackKey = ({String source, String trackId});

class CatalogTrackDetailData {
  final String source;
  final String trackId;
  final ProgramModel? program;
  final MarketplaceTrack? communityTrack;
  final MarketplaceTrackDetail? communityDetail;
  final bool isFromCache;
  final DateTime? cachedAt;
  final String? errorMessage;

  const CatalogTrackDetailData({
    required this.source,
    required this.trackId,
    this.program,
    this.communityTrack,
    this.communityDetail,
    this.isFromCache = false,
    this.cachedAt,
    this.errorMessage,
  });

  bool get isCommunity => source == 'community';
}

final catalogTrackDetailProvider =
    FutureProvider.family<CatalogTrackDetailData?, CatalogTrackKey>((
      ref,
      key,
    ) async {
      if (key.source == 'prebuilt') {
        final program = await ref
            .watch(programRepositoryProvider)
            .loadBundledAssetById(key.trackId);
        if (program == null) return null;
        return CatalogTrackDetailData(
          source: 'prebuilt',
          trackId: key.trackId,
          program: program,
        );
      }

      if (key.source == 'community') {
        final repo = ref.watch(marketplaceRepositoryProvider);
        final result = await repo.getTrackDetail(key.trackId);
        final detail = result.detail;
        if (detail == null) {
          if (result.errorMessage != null) {
            return CatalogTrackDetailData(
              source: 'community',
              trackId: key.trackId,
              isFromCache: result.isFromCache,
              cachedAt: result.cachedAt,
              errorMessage: result.errorMessage,
            );
          }
          return null;
        }

        ProgramModel? parsedProgram;
        String? payloadError;
        try {
          parsedProgram = repo.parseAndValidatePayload(
            detail,
            localProgramId: 'mp-${detail.track.id}',
          );
        } catch (error) {
          payloadError = error.toString();
        }

        return CatalogTrackDetailData(
          source: 'community',
          trackId: key.trackId,
          program: parsedProgram,
          communityTrack: detail.track,
          communityDetail: detail,
          isFromCache: result.isFromCache,
          cachedAt: result.cachedAt,
          errorMessage: result.errorMessage ?? payloadError,
        );
      }

      return null;
    });

/// Invalidates all catalog & program providers after local track changes.
void invalidateCatalogAndProgramProviders(WidgetRef ref) {
  ref.invalidate(savedCatalogTracksProvider);
  ref.invalidate(availableProgramsProvider);
  ref.invalidate(currentProgramProvider);
  ref.invalidate(completedWorkoutSessionsProvider);
  ref.invalidate(nextWorkoutDayProvider);
}

/// Clears or reassigns the active selection when [removedProgramId] is deleted.
Future<void> clearSelectedProgramIfMatches(
  WidgetRef ref,
  String removedProgramId,
) async {
  final String? currentSelected = ref.read(selectedProgramIdProvider);
  if (currentSelected != removedProgramId) return;

  final remaining = await ref.read(programRepositoryProvider).getSavedTracks();
  if (remaining.isNotEmpty) {
    await ref
        .read(selectedProgramIdProvider.notifier)
        .select(remaining.first.programId);
    return;
  }

  await ref.read(selectedProgramIdProvider.notifier).select(null);
}
