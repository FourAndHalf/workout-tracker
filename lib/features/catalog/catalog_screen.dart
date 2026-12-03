import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/accent.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/ledger.dart';
import '../../core/widgets/sliding_segmented_control.dart';
import '../../data/models/marketplace_model.dart';
import '../../data/models/program_model.dart';
import '../program/program_providers.dart';
import 'catalog_providers.dart';
import 'catalog_track_detail_screen.dart';

/// Unified Workout Catalog & Marketplace screen with Prebuilt (4 programs +
/// 8 splits) and Community segments.
///
/// Design rule: 0 coral [AccentButton]s on this screen; tapping a card opens
/// [CatalogTrackDetailScreen].
class CatalogScreen extends ConsumerStatefulWidget {
  final int initialSegment;
  final void Function(String source, String trackId)? onSelectTrack;

  const CatalogScreen({
    super.key,
    this.initialSegment = 0,
    this.onSelectTrack,
  });

  @override
  ConsumerState<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends ConsumerState<CatalogScreen>
    with SingleTickerProviderStateMixin {
  late int _segment = widget.initialSegment.clamp(0, 1);
  late final AnimationController _segmentAnim;
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _segmentAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: _segment.toDouble(),
    );
    _searchController = TextEditingController(
      text: ref.read(catalogQueryProvider).search,
    );
  }

  @override
  void dispose() {
    _segmentAnim.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _selectSegment(int index) {
    final clamped = index.clamp(0, 1);
    if (_segment == clamped) return;
    HapticFeedback.selectionClick();
    setState(() => _segment = clamped);
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _segmentAnim.value = clamped.toDouble();
    } else {
      _segmentAnim.animateTo(clamped.toDouble(), curve: Curves.easeOutCubic);
    }
  }

  void _openTrack(String source, String trackId) {
    if (widget.onSelectTrack != null) {
      widget.onSelectTrack!(source, trackId);
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/catalog/$source/$trackId');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CatalogTrackDetailScreen(source: source, trackId: trackId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(catalogQueryProvider);
    final savedAsync = ref.watch(savedCatalogTracksProvider);
    final savedTracks = savedAsync.value ?? const <ProgramModel>[];
    final String? selectedProgramId = ref.watch(selectedProgramIdProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Workout Catalog')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: AnimatedBuilder(
              animation: _segmentAnim,
              builder: (context, _) => SlidingSegmentedControl(
                labels: const ['Prebuilt', 'Community'],
                position: _segmentAnim.value,
                onSelected: _selectSegment,
              ),
            ),
          ),
          _CatalogFiltersBar(
            query: query,
            isCommunity: _segment == 1,
            searchController: _searchController,
            onSearchChanged: (value) =>
                ref.read(catalogQueryProvider.notifier).setSearch(value),
            onClearSearch: () {
              _searchController.clear();
              ref.read(catalogQueryProvider.notifier).setSearch('');
            },
            onKindChanged: (kind) =>
                ref.read(catalogQueryProvider.notifier).setTrackKind(kind),
            onSettingChanged: (setting) =>
                ref.read(catalogQueryProvider.notifier).setSetting(setting),
            onDaysChanged: (days) =>
                ref.read(catalogQueryProvider.notifier).setDaysPerWeek(days),
            onLevelChanged: (level) =>
                ref.read(catalogQueryProvider.notifier).setLevel(level),
            onSortChanged: (sort) =>
                ref.read(catalogQueryProvider.notifier).setSort(sort),
            onResetFilters: () {
              _searchController.clear();
              ref.read(catalogQueryProvider.notifier).resetFilters();
            },
          ),
          Expanded(
            child: _segment == 0
                ? _PrebuiltCatalogList(
                    query: query,
                    savedTracks: savedTracks,
                    selectedProgramId: selectedProgramId,
                    onClearFilters: () {
                      _searchController.clear();
                      ref.read(catalogQueryProvider.notifier).resetFilters();
                    },
                    onSelectTrack: (id) => _openTrack('prebuilt', id),
                  )
                : _CommunityCatalogList(
                    query: query,
                    savedTracks: savedTracks,
                    selectedProgramId: selectedProgramId,
                    onClearFilters: () {
                      _searchController.clear();
                      ref.read(catalogQueryProvider.notifier).resetFilters();
                    },
                    onSelectTrack: (id) => _openTrack('community', id),
                  ),
          ),
        ],
      ),
    );
  }
}

class _CatalogFiltersBar extends StatelessWidget {
  final MarketplaceQuery query;
  final bool isCommunity;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final ValueChanged<String?> onKindChanged;
  final ValueChanged<String?> onSettingChanged;
  final ValueChanged<int?> onDaysChanged;
  final ValueChanged<String?> onLevelChanged;
  final ValueChanged<MarketplaceSort> onSortChanged;
  final VoidCallback onResetFilters;

  const _CatalogFiltersBar({
    required this.query,
    required this.isCommunity,
    required this.searchController,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onKindChanged,
    required this.onSettingChanged,
    required this.onDaysChanged,
    required this.onLevelChanged,
    required this.onSortChanged,
    required this.onResetFilters,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('catalog-search'),
            controller: searchController,
            onChanged: onSearchChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: isCommunity
                  ? 'Search title, description, or tags'
                  : 'Search programs and splits',
              prefixIcon: Icon(
                LucideIcons600.search,
                size: 18,
                color: colors.textMuted,
              ),
              suffixIcon: query.search.isNotEmpty
                  ? IconButton(
                      key: const Key('catalog-search-clear'),
                      tooltip: 'Clear search',
                      icon: Icon(
                        LucideIcons600.x,
                        size: 18,
                        color: colors.textMuted,
                      ),
                      onPressed: onClearSearch,
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip(
                  key: const Key('catalog-filter-kind-all'),
                  label: 'All',
                  selected: query.trackKind == null,
                  onTap: () => onKindChanged(null),
                ),
                const SizedBox(width: 6),
                _chip(
                  key: const Key('catalog-filter-kind-program'),
                  label: 'Programs',
                  selected: query.trackKind == 'program',
                  onTap: () => onKindChanged('program'),
                ),
                const SizedBox(width: 6),
                _chip(
                  key: const Key('catalog-filter-kind-split'),
                  label: 'Splits',
                  selected: query.trackKind == 'split',
                  onTap: () => onKindChanged('split'),
                ),
                _chipDivider(colors),
                _chip(
                  key: const Key('catalog-filter-setting-all'),
                  label: 'All settings',
                  selected: query.setting == null,
                  onTap: () => onSettingChanged(null),
                ),
                const SizedBox(width: 6),
                _chip(
                  key: const Key('catalog-filter-setting-gym'),
                  label: 'Gym',
                  selected: query.setting == 'gym',
                  onTap: () => onSettingChanged('gym'),
                ),
                const SizedBox(width: 6),
                _chip(
                  key: const Key('catalog-filter-setting-home'),
                  label: 'Home',
                  selected: query.setting == 'home',
                  onTap: () => onSettingChanged('home'),
                ),
                if (isCommunity) ...[
                  _chipDivider(colors),
                  _chip(
                    key: const Key('catalog-sort-popular'),
                    label: 'Popular',
                    selected: query.sort == MarketplaceSort.popular,
                    onTap: () => onSortChanged(MarketplaceSort.popular),
                  ),
                  const SizedBox(width: 6),
                  _chip(
                    key: const Key('catalog-sort-newest'),
                    label: 'Newest',
                    selected: query.sort == MarketplaceSort.newest,
                    onTap: () => onSortChanged(MarketplaceSort.newest),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip(
                  key: const Key('catalog-filter-days-any'),
                  label: 'Any days',
                  selected: query.daysPerWeek == null,
                  onTap: () => onDaysChanged(null),
                ),
                for (final days in const [3, 4, 5, 6]) ...[
                  const SizedBox(width: 6),
                  _chip(
                    key: ValueKey('catalog-filter-days-$days'),
                    label: '$days days/wk',
                    selected: query.daysPerWeek == days,
                    onTap: () => onDaysChanged(days),
                  ),
                ],
                _chipDivider(colors),
                _chip(
                  key: const Key('catalog-filter-level-all'),
                  label: 'All levels',
                  selected: query.level == null,
                  onTap: () => onLevelChanged(null),
                ),
                for (final level in const [
                  'Beginner',
                  'Intermediate',
                  'Advanced',
                ]) ...[
                  const SizedBox(width: 6),
                  _chip(
                    key: ValueKey('catalog-filter-level-$level'),
                    label: level,
                    selected: query.level == level,
                    onTap: () => onLevelChanged(level),
                  ),
                ],
                if (query.hasActiveFilters) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    key: const Key('catalog-clear-filters'),
                    onPressed: onResetFilters,
                    child: const Text('Clear'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return AccentChip(
      key: key,
      label: label,
      dense: true,
      selected: selected,
      onTap: onTap,
    );
  }

  Widget _chipDivider(AppColors colors) => Container(
    width: 1,
    height: 20,
    margin: const EdgeInsets.symmetric(horizontal: 10),
    color: colors.border,
  );
}

class _PrebuiltCatalogList extends ConsumerWidget {
  final MarketplaceQuery query;
  final List<ProgramModel> savedTracks;
  final String? selectedProgramId;
  final VoidCallback onClearFilters;
  final ValueChanged<String> onSelectTrack;

  const _PrebuiltCatalogList({
    required this.query,
    required this.savedTracks,
    required this.selectedProgramId,
    required this.onClearFilters,
    required this.onSelectTrack,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bundledAsync = ref.watch(bundledCatalogTracksProvider);
    final colors = context.colors;
    final savedIds = {for (final t in savedTracks) t.programId};

    return bundledAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => EmptyState(
        icon: LucideIcons600.triangleAlert,
        message: 'Could not load prebuilt catalog',
        subtitle: err.toString(),
        actionLabel: 'Retry',
        onAction: () => ref.invalidate(bundledCatalogTracksProvider),
      ),
      data: (all) {
        final filtered = filterPrebuiltCatalog(all, query);
        if (filtered.isEmpty) {
          return EmptyState(
            icon: LucideIcons600.search,
            message: 'No prebuilt tracks match',
            subtitle: 'Try clearing or adjusting your search filters.',
            actionLabel: query.hasActiveFilters ? 'Clear filters' : null,
            onAction: query.hasActiveFilters ? onClearFilters : null,
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          itemCount: filtered.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            if (index == 0) {
              final programCount = filtered.where((t) => !t.isSplit).length;
              final splitCount = filtered.where((t) => t.isSplit).length;
              return Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: MicroLabel(
                  '$programCount programs · $splitCount splits · offline ready',
                  color: colors.textMuted,
                ),
              );
            }
            final track = filtered[index - 1];
            return _PrebuiltTrackCard(
              track: track,
              isEnrolled: savedIds.contains(track.programId),
              isSelected: track.programId == selectedProgramId,
              onTap: () => onSelectTrack(track.programId),
            );
          },
        );
      },
    );
  }
}

class _PrebuiltTrackCard extends StatelessWidget {
  final ProgramModel track;
  final bool isEnrolled;
  final bool isSelected;
  final VoidCallback onTap;

  const _PrebuiltTrackCard({
    required this.track,
    required this.isEnrolled,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final days =
        track.daysPerWeek ??
        (track.weeks.isNotEmpty ? track.weeks.first.trainingDays.length : 0);
    final weeksCount = track.weeks.length;
    final kindLabel = track.isSplit ? 'Split' : 'Program';

    return AppCard(
      key: ValueKey('catalog-prebuilt-${track.programId}'),
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      borderColor: isSelected ? colors.accent.withValues(alpha: 0.7) : null,
      borderWidth: isSelected ? 1.5 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  track.programName,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (isEnrolled) ...[
                StatusBadge(
                  isSelected ? 'Active' : 'Enrolled',
                  icon: LucideIcons600.check,
                  foreground: colors.success,
                  background: colors.successContainer,
                ),
              ] else
                Icon(
                  LucideIcons600.chevronRight,
                  size: 18,
                  color: colors.textMuted,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _KindPill(kindLabel),
              if (track.level != null && track.level!.isNotEmpty)
                MicroLabel(
                  track.level!,
                  size: 10,
                  color: catalogLevelColor(context, track.level),
                ),
              if (track.setting != null && track.setting!.isNotEmpty)
                MicroLabel(formatSettingLabel(track.setting!), size: 10),
              if (days > 0) MicroLabel('$days days/wk', size: 10),
              if (weeksCount > 0)
                MicroLabel(
                  '$weeksCount ${weeksCount == 1 ? 'wk' : 'wks'}',
                  size: 10,
                ),
            ],
          ),
          if (track.description != null &&
              track.description!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              track.description!.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CommunityCatalogList extends ConsumerWidget {
  final MarketplaceQuery query;
  final List<ProgramModel> savedTracks;
  final String? selectedProgramId;
  final VoidCallback onClearFilters;
  final ValueChanged<String> onSelectTrack;

  const _CommunityCatalogList({
    required this.query,
    required this.savedTracks,
    required this.selectedProgramId,
    required this.onClearFilters,
    required this.onSelectTrack,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(communityTracksProvider);
    final notifier = ref.read(communityTracksProvider.notifier);
    final colors = context.colors;

    if (state.isLoading && state.tracks.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    final localByMarketplaceId = <String, ProgramModel>{};
    for (final local in savedTracks) {
      final mpId = local.marketplaceTrackId;
      if (mpId == null || mpId.isEmpty) continue;
      final existing = localByMarketplaceId[mpId];
      if (existing == null || local.sourceType == 'marketplace') {
        localByMarketplaceId[mpId] = local;
      }
    }

    final showBanner =
        !state.isConfigured || state.isFromCache || state.errorMessage != null;

    if (state.tracks.isEmpty) {
      return RefreshIndicator(
        onRefresh: notifier.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            if (showBanner) ...[
              _CommunityStatusBanner(state: state, onRetry: notifier.refresh),
              const SizedBox(height: 12),
            ],
            if (!state.isConfigured && !state.isFromCache)
              const EmptyState(
                icon: LucideIcons600.globe,
                message: 'Community Marketplace unavailable',
                subtitle:
                    'Browse Prebuilt programs and splits offline, or configure Supabase to discover shared tracks.',
              )
            else if (state.errorMessage != null && !state.isFromCache)
              EmptyState(
                icon: LucideIcons600.wifiOff,
                message: 'Could not load community tracks',
                subtitle: state.errorMessage,
                actionLabel: 'Retry',
                onAction: notifier.refresh,
              )
            else
              EmptyState(
                icon: LucideIcons600.search,
                message: 'No community tracks found',
                subtitle: query.hasActiveFilters
                    ? 'Try clearing or adjusting your search filters.'
                    : 'Publish a custom track from Programs to share it with the community.',
                actionLabel: query.hasActiveFilters ? 'Clear filters' : null,
                onAction: query.hasActiveFilters ? onClearFilters : null,
              ),
          ],
        ),
      );
    }

    final itemCount =
        state.tracks.length +
        (showBanner ? 1 : 0) +
        (state.hasMore ? 1 : 0);

    return RefreshIndicator(
      onRefresh: notifier.refresh,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          var trackIndex = index;
          if (showBanner) {
            if (index == 0) {
              return _CommunityStatusBanner(
                state: state,
                onRetry: notifier.refresh,
              );
            }
            trackIndex -= 1;
          }

          if (trackIndex >= state.tracks.length) {
            return Center(
              child: state.isLoadingMore
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: CircularProgressIndicator(),
                    )
                  : OutlinedButton.icon(
                      key: const Key('catalog-load-more'),
                      icon: Icon(
                        LucideIcons600.chevronsDown,
                        size: 16,
                        color: colors.textPrimary,
                      ),
                      label: const Text('Load more'),
                      onPressed: notifier.loadMore,
                    ),
            );
          }

          final track = state.tracks[trackIndex];
          final local = localByMarketplaceId[track.id];
          return _CommunityTrackCard(
            track: track,
            localTrack: local,
            isSelected: local != null && local.programId == selectedProgramId,
            onTap: () => onSelectTrack(track.id),
          );
        },
      ),
    );
  }
}

class _CommunityStatusBanner extends StatelessWidget {
  final CommunityTracksState state;
  final VoidCallback onRetry;

  const _CommunityStatusBanner({required this.state, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    final bool isUnconfigured = !state.isConfigured;
    final Color bg = isUnconfigured ? colors.surface : colors.warningContainer;
    final Color fg = isUnconfigured ? colors.textSecondary : colors.warning;
    final IconData icon = isUnconfigured
        ? LucideIcons600.cloudOff
        : LucideIcons600.wifiOff;
    final String message;

    if (isUnconfigured) {
      message = state.isFromCache
          ? 'Community Marketplace is unconfigured in this build. Showing cached tracks.'
          : 'Community Marketplace is unconfigured in this build. Add Supabase credentials to browse online tracks.';
    } else if (state.errorMessage != null) {
      message = state.isFromCache
          ? '${state.errorMessage} Showing cached tracks.'
          : state.errorMessage!;
    } else {
      message = 'Showing cached community tracks.';
    }

    return Container(
      key: const Key('catalog-community-banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: isUnconfigured ? Border.all(color: colors.border) : null,
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(
                color: fg,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (!isUnconfigured && state.errorMessage != null)
            TextButton(
              key: const Key('catalog-community-retry'),
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }
}

class _CommunityTrackCard extends StatelessWidget {
  final MarketplaceTrack track;
  final ProgramModel? localTrack;
  final bool isSelected;
  final VoidCallback onTap;

  const _CommunityTrackCard({
    required this.track,
    required this.localTrack,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final hasUpdate =
        localTrack != null &&
        localTrack!.sourceType == 'marketplace' &&
        (localTrack!.marketplaceVersion ?? 0) < track.latestVersion;

    return AppCard(
      key: ValueKey('catalog-community-${track.id}'),
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      borderColor: isSelected ? colors.accent.withValues(alpha: 0.7) : null,
      borderWidth: isSelected ? 1.5 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'by ${track.authorDisplayName}',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: colors.border),
                ),
                child: Text(
                  'v${track.latestVersion}',
                  style: AppText.metricTable.copyWith(fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _KindPill(track.isSplit ? 'Split' : 'Program'),
              if (track.level != null && track.level!.isNotEmpty)
                MicroLabel(
                  track.level!,
                  size: 10,
                  color: catalogLevelColor(context, track.level),
                ),
              if (track.setting != null && track.setting!.isNotEmpty)
                MicroLabel(formatSettingLabel(track.setting!), size: 10),
              MicroLabel('${track.daysPerWeek} days/wk', size: 10),
              MicroLabel(
                track.isRepeatingSplit
                    ? 'Repeating'
                    : '${track.durationWeeks} ${track.durationWeeks == 1 ? 'wk' : 'wks'}',
                size: 10,
              ),
              Text(
                '${track.importCount} ${track.importCount == 1 ? 'import' : 'imports'}',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (hasUpdate)
                StatusBadge(
                  'Update v${track.latestVersion}',
                  foreground: colors.info,
                  background: colors.infoContainer,
                )
              else if (localTrack != null)
                StatusBadge(
                  isSelected ? 'Active' : 'Enrolled',
                  icon: LucideIcons600.check,
                  foreground: colors.success,
                  background: colors.successContainer,
                ),
            ],
          ),
          if (track.description.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              track.description.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
                height: 1.4,
              ),
            ),
          ],
          if (track.tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in track.tags.take(5))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Text(
                      tag,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _KindPill extends StatelessWidget {
  final String label;
  const _KindPill(this.label);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          label.toUpperCase(),
          style: AppText.labelUppercase.copyWith(color: colors.textSecondary),
        ),
      ),
    );
  }
}

/// Semantic level color matching `design/DESIGN.md`.
Color catalogLevelColor(BuildContext context, String? level) {
  final colors = context.colors;
  switch (level) {
    case 'Beginner':
      return colors.success;
    case 'Advanced':
      return colors.warning;
    default:
      return colors.info;
  }
}

/// Human-readable setting label (`gym`, `home`, `both`).
String formatSettingLabel(String raw) => switch (raw.trim().toLowerCase()) {
  'gym' => 'Gym',
  'home' => 'Home',
  'both' => 'Gym & Home',
  _ => raw,
};
