import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/workout_estimate.dart';
import '../../core/widgets/accent.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/ledger.dart';
import '../../data/models/library_model.dart';
import '../../data/models/marketplace_model.dart';
import '../../data/models/program_model.dart';
import '../../main.dart';
import '../../services/marketplace_service.dart';
import '../explore/explore_providers.dart';
import '../explore/widgets/exercise_detail.dart';
import '../program/program_providers.dart';
import '../workout/providers/active_workout_session_notifier.dart';
import 'catalog_providers.dart';
import 'catalog_screen.dart' show catalogLevelColor, formatSettingLabel;

/// Detail screen for a Prebuilt (`source == 'prebuilt'`) or Community
/// (`source == 'community'`) catalog track.
///
/// Enforces at most 1 enabled coral [AccentButton] and blocks updating or
/// removing a track while a workout on that track is active.
class CatalogTrackDetailScreen extends ConsumerStatefulWidget {
  final String source;
  final String trackId;

  const CatalogTrackDetailScreen({
    super.key,
    required this.source,
    required this.trackId,
  });

  @override
  ConsumerState<CatalogTrackDetailScreen> createState() =>
      _CatalogTrackDetailScreenState();
}

class _CatalogTrackDetailScreenState
    extends ConsumerState<CatalogTrackDetailScreen> {
  int _selectedWeekIndex = 0;
  bool _busy = false;

  CatalogTrackKey get _key => (source: widget.source, trackId: widget.trackId);

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _openPrograms() {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/programs');
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _usePrebuilt(ProgramModel program) async {
    final active = ref.read(activeWorkoutSessionProvider);
    final String? selectedId = ref.read(selectedProgramIdProvider);
    if (active != null && selectedId != program.programId) {
      _showSnack('Finish your active workout before switching.');
      return;
    }

    setState(() => _busy = true);
    try {
      await ref
          .read(programRepositoryProvider)
          .enrollBundledTrack(widget.trackId);
      await ref
          .read(selectedProgramIdProvider.notifier)
          .select(program.programId);
      invalidateCatalogAndProgramProviders(ref);
      HapticFeedback.lightImpact();
      if (!mounted) return;
      _showSnack('Enrolled "${program.programName}".');
      _openPrograms();
    } catch (error) {
      _showSnack(friendlyMarketplaceError(error, action: 'enroll this track'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importCommunity(MarketplaceTrackDetail detail) async {
    setState(() => _busy = true);
    try {
      final saved = await ref
          .read(marketplaceRepositoryProvider)
          .importMarketplaceTrack(detail);
      final active = ref.read(activeWorkoutSessionProvider);
      if (active == null) {
        await ref
            .read(selectedProgramIdProvider.notifier)
            .select(saved.programId);
      }
      invalidateCatalogAndProgramProviders(ref);
      HapticFeedback.lightImpact();
      if (!mounted) return;
      if (active == null) {
        _showSnack('Imported "${saved.programName}".');
        _openPrograms();
      } else {
        _showSnack(
          'Imported "${saved.programName}". Finish your active workout before switching to it.',
        );
      }
    } catch (error) {
      _showSnack(friendlyMarketplaceError(error, action: 'import this track'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateCommunity(
    ProgramModel localTrack,
    MarketplaceTrackDetail detail,
  ) async {
    final active = ref.read(activeWorkoutSessionProvider);
    if (active != null && active.programId == localTrack.programId) {
      _showSnack(
        'Finish or discard your active workout before modifying this track.',
      );
      return;
    }

    setState(() => _busy = true);
    try {
      final updated = await ref
          .read(marketplaceRepositoryProvider)
          .updateImportedTrack(localTrack.programId, detail: detail);
      invalidateCatalogAndProgramProviders(ref);
      ref.invalidate(catalogTrackDetailProvider(_key));
      HapticFeedback.lightImpact();
      _showSnack(
        'Updated "${updated.programName}" to v${updated.marketplaceVersion ?? detail.latestVersion.version}.',
      );
    } catch (error) {
      _showSnack(friendlyMarketplaceError(error, action: 'update this track'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openImportedInPrograms(ProgramModel localTrack) async {
    final active = ref.read(activeWorkoutSessionProvider);
    final String? selectedId = ref.read(selectedProgramIdProvider);
    if (selectedId != localTrack.programId) {
      if (active != null) {
        _showSnack('Finish your active workout before switching.');
        return;
      }
      await ref
          .read(selectedProgramIdProvider.notifier)
          .select(localTrack.programId);
    }
    if (!mounted) return;
    _openPrograms();
  }

  Future<void> _cloneAndCustomize(
    ProgramModel program,
    LibraryModel? library,
  ) async {
    setState(() => _busy = true);
    try {
      final newId = 'custom-${DateTime.now().millisecondsSinceEpoch}';
      final cloned = await ref
          .read(programRepositoryProvider)
          .cloneTrackToCustom(
            program,
            newProgramId: newId,
            newName: '${program.programName} (Custom)',
            library: library,
          );
      if (ref.read(activeWorkoutSessionProvider) == null) {
        await ref
            .read(selectedProgramIdProvider.notifier)
            .select(cloned.programId);
      }
      invalidateCatalogAndProgramProviders(ref);
      HapticFeedback.lightImpact();
      if (!mounted) return;
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.push('/track-builder/${cloned.programId}');
      } else {
        _showSnack('Cloned "${cloned.programName}" to your custom tracks.');
      }
    } catch (error) {
      _showSnack(friendlyMarketplaceError(error, action: 'clone this track'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeLocalTrack(ProgramModel localTrack) async {
    final active = ref.read(activeWorkoutSessionProvider);
    if (active != null && active.programId == localTrack.programId) {
      _showSnack(
        'Finish or discard your active workout before modifying this track.',
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.colors;
        return AlertDialog(
          title: Text('Remove "${localTrack.programName}"?'),
          content: const Text(
            'This removes the track from your saved list. Past workout sessions stay intact in History.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: colors.error),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Remove'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(programRepositoryProvider)
          .deleteSavedTrack(localTrack.programId);
      await clearSelectedProgramIfMatches(ref, localTrack.programId);
      invalidateCatalogAndProgramProviders(ref);
      HapticFeedback.lightImpact();
      _showSnack('Removed "${localTrack.programName}".');
    } catch (error) {
      _showSnack(friendlyMarketplaceError(error, action: 'remove this track'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reportTrack(MarketplaceTrack track) async {
    final result = await showDialog<({MarketplaceReportReason reason, String details})>(
      context: context,
      builder: (_) => _ReportTrackDialog(trackTitle: track.title),
    );
    if (result == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(marketplaceRepositoryProvider)
          .reportTrack(
            trackId: track.id,
            reason: result.reason,
            details: result.details,
          );
      ref.read(communityTracksProvider.notifier).hideTrackLocally(track.id);
      ref.invalidate(locallyReportedTrackIdsProvider);
      if (!mounted) return;
      _showSnack('Report submitted. Track hidden from your feed.');
      Navigator.of(context).maybePop();
    } catch (error) {
      _showSnack(friendlyMarketplaceError(error, action: 'submit report'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unpublishTrack(
    MarketplaceTrack track,
    ProgramModel? localTrack,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.colors;
        return AlertDialog(
          title: Text('Unpublish "${track.title}"?'),
          content: const Text(
            'This removes the listing from Community Marketplace. Your local custom track stays saved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: colors.error),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Unpublish'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(marketplaceRepositoryProvider)
          .unpublishTrack(
            marketplaceTrackId: track.id,
            localProgramId: localTrack?.programId,
          );
      ref.read(communityTracksProvider.notifier).hideTrackLocally(track.id);
      invalidateCatalogAndProgramProviders(ref);
      if (!mounted) return;
      _showSnack('Unpublished from Community Marketplace.');
      Navigator.of(context).maybePop();
    } catch (error) {
      _showSnack(friendlyMarketplaceError(error, action: 'unpublish track'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(catalogTrackDetailProvider(_key));
    final library = ref.watch(libraryProvider).value;
    final savedTracks =
        ref.watch(savedCatalogTracksProvider).value ?? const <ProgramModel>[];
    final String? selectedId = ref.watch(selectedProgramIdProvider);
    final activeWorkout = ref.watch(activeWorkoutSessionProvider);
    final currentUserId = ref.watch(marketplaceRepositoryProvider).currentUserId;

    return Scaffold(
      appBar: AppBar(title: const Text('Track Details')),
      body: detailAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => EmptyState(
          icon: LucideIcons600.triangleAlert,
          message: 'Could not load track details',
          subtitle: friendlyMarketplaceError(err, action: 'load track details'),
          actionLabel: 'Retry',
          onAction: () => ref.invalidate(catalogTrackDetailProvider(_key)),
        ),
        data: (data) {
          if (data == null ||
              (data.program == null && data.communityTrack == null)) {
            return EmptyState(
              icon: LucideIcons600.search,
              message: 'Track not found',
              subtitle: data?.errorMessage ?? 'This track may have been removed.',
            );
          }

          final localTrack = findLocalMatchForCatalogTrack(
            savedTracks,
            source: widget.source,
            trackId: widget.trackId,
          );
          return _buildBody(
            context,
            data: data,
            library: library,
            localTrack: localTrack,
            selectedId: selectedId,
            activeWorkout: activeWorkout,
            currentUserId: currentUserId,
          );
        },
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required CatalogTrackDetailData data,
    required LibraryModel? library,
    required ProgramModel? localTrack,
    required String? selectedId,
    required ActiveWorkoutBannerInfo? activeWorkout,
    required String? currentUserId,
  }) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final program = data.program;
    final communityTrack = data.communityTrack;
    final communityDetail = data.communityDetail;

    final title = communityTrack?.title ?? program?.programName ?? '';
    final setting = communityTrack?.setting ?? program?.setting;
    final level = communityTrack?.level ?? program?.level;
    final daysPerWeek =
        communityTrack?.daysPerWeek ??
        program?.daysPerWeek ??
        (program != null && program.weeks.isNotEmpty
            ? program.weeks.first.trainingDays.length
            : 0);
    final durationWeeks =
        communityTrack?.durationWeeks ?? program?.weeks.length ?? 0;
    final isRepeatingSplit =
        communityTrack?.isRepeatingSplit ?? program?.isRepeatingSplit ?? false;
    final isSplit =
        communityTrack?.isSplit ?? program?.isSplit ?? false;
    final description =
        (communityTrack?.description.trim().isNotEmpty ?? false)
        ? communityTrack!.description.trim()
        : (program?.description?.trim() ?? '');

    final isSelected =
        localTrack != null && selectedId == localTrack.programId;
    final isActiveOnThisTrack =
        activeWorkout != null &&
        localTrack != null &&
        activeWorkout.programId == localTrack.programId;
    final hasUpdate =
        data.isCommunity &&
        communityTrack != null &&
        localTrack != null &&
        localTrack.sourceType == 'marketplace' &&
        (localTrack.marketplaceVersion ?? 0) < communityTrack.latestVersion;
    final isAuthor =
        data.isCommunity &&
        communityTrack != null &&
        currentUserId != null &&
        communityTrack.authorId == currentUserId;

    final weeks = program?.weeks ?? const <WeekModel>[];
    final safeWeekIdx = weeks.isEmpty
        ? 0
        : _selectedWeekIndex.clamp(0, weeks.length - 1);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
      children: [
        if (data.isFromCache) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                Icon(LucideIcons600.wifiOff, size: 15, color: colors.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Showing cached track details.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            MicroLabel(
              data.isCommunity
                  ? 'Community · ${isSplit ? 'Split' : 'Program'}'
                  : 'Prebuilt · ${isSplit ? 'Split' : 'Program'}',
              size: 10,
            ),
            if (setting != null && setting.isNotEmpty)
              MicroLabel(formatSettingLabel(setting), size: 10),
            if (daysPerWeek > 0) MicroLabel('$daysPerWeek days/wk', size: 10),
            MicroLabel(
              isRepeatingSplit
                  ? 'Repeating split'
                  : '$durationWeeks ${durationWeeks == 1 ? 'week' : 'weeks'}',
              size: 10,
            ),
            if (communityTrack != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: colors.border),
                ),
                child: Text(
                  'v${communityTrack.latestVersion}',
                  style: AppText.metricTable.copyWith(fontSize: 11),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          title,
          style: textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (communityTrack != null)
              Text(
                'By ${communityTrack.authorDisplayName} · ${communityTrack.importCount} ${communityTrack.importCount == 1 ? 'import' : 'imports'}',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            if (level != null && level.isNotEmpty)
              MicroLabel(
                level,
                size: 10,
                color: catalogLevelColor(context, level),
              ),
            if (localTrack != null)
              StatusBadge(
                isSelected ? 'Active' : 'Enrolled',
                icon: LucideIcons600.check,
                foreground: colors.success,
                background: colors.successContainer,
              ),
          ],
        ),
        if (description.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            description,
            style: textTheme.bodyMedium?.copyWith(
              color: colors.textSecondary,
              height: 1.45,
            ),
          ),
        ],
        if (communityTrack != null && communityTrack.tags.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in communityTrack.tags)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Text(
                    tag,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (communityDetail != null &&
            communityDetail.latestVersion.changelog.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          AppCard(
            flat: true,
            color: colors.surface,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MicroLabel(
                  'v${communityDetail.latestVersion.version} changelog',
                  size: 10,
                ),
                const SizedBox(height: 4),
                Text(
                  communityDetail.latestVersion.changelog.trim(),
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (isActiveOnThisTrack) ...[
          const SizedBox(height: 12),
          Container(
            key: const Key('catalog-active-workout-guard-banner'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.warningContainer,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                Icon(LucideIcons600.lock, size: 16, color: colors.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Active workout in progress on this track. Finish or discard it before updating or removing.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.warning,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        _buildPrimaryAction(
          context,
          data: data,
          program: program,
          communityTrack: communityTrack,
          communityDetail: communityDetail,
          localTrack: localTrack,
          isSelected: isSelected,
          hasUpdate: hasUpdate,
        ),
        const SizedBox(height: 10),
        _buildSecondaryActions(
          context,
          program: program,
          communityTrack: communityTrack,
          localTrack: localTrack,
          isAuthor: isAuthor,
          isActiveOnThisTrack: isActiveOnThisTrack,
        ),
        if (program != null && weeks.isNotEmpty) ...[
          const SizedBox(height: 24),
          ModuleHeader(
            weeks.length == 1 ? 'Workout schedule' : 'Schedule preview',
            subtitle:
                'Tap a day to view exercises. Tap a library exercise for photos and steps.',
          ),
          if (weeks.length > 1) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < weeks.length; i++) ...[
                    AccentChip(
                      key: ValueKey('detail-week-$i'),
                      label: 'Week ${weeks[i].number}',
                      dense: true,
                      selected: i == safeWeekIdx,
                      onTap: () => setState(() => _selectedWeekIndex = i),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          for (final day in weeks[safeWeekIdx].days)
            _PreviewDayCard(day: day, library: library),
          if (program.weeklySets.isNotEmpty) ...[
            const SizedBox(height: 12),
            WeeklySetsCard(program: program, library: library),
          ],
          if (weeks.length > 1) ...[
            const SizedBox(height: 16),
            _WeeksOverviewCard(weeks: weeks),
          ],
        ] else if (data.errorMessage != null) ...[
          const SizedBox(height: 20),
          EmptyState(
            icon: LucideIcons600.triangleAlert,
            message: 'Workout preview unavailable',
            subtitle: data.errorMessage,
          ),
        ],
      ],
    );
  }

  Widget _buildPrimaryAction(
    BuildContext context, {
    required CatalogTrackDetailData data,
    required ProgramModel? program,
    required MarketplaceTrack? communityTrack,
    required MarketplaceTrackDetail? communityDetail,
    required ProgramModel? localTrack,
    required bool isSelected,
    required bool hasUpdate,
  }) {
    if (!data.isCommunity && program != null) {
      if (isSelected) {
        return AccentButton(
          key: const Key('catalog-primary-action'),
          icon: LucideIcons600.arrowRight,
          label: 'Open in Programs',
          onPressed: _busy ? null : _openPrograms,
        );
      }
      return AccentButton(
        key: const Key('catalog-primary-action'),
        icon: LucideIcons600.play,
        label: 'Use this track',
        onPressed: _busy ? null : () => _usePrebuilt(program),
      );
    }

    if (communityDetail != null && communityTrack != null) {
      if (localTrack == null) {
        return AccentButton(
          key: const Key('catalog-primary-action'),
          icon: LucideIcons600.download,
          label: 'Import & Use',
          onPressed: _busy ? null : () => _importCommunity(communityDetail),
        );
      }
      if (hasUpdate) {
        return AccentButton(
          key: const Key('catalog-primary-action'),
          icon: LucideIcons600.refreshCw,
          label: 'Update to v${communityTrack.latestVersion}',
          onPressed: _busy
              ? null
              : () => _updateCommunity(localTrack, communityDetail),
        );
      }
      return AccentButton(
        key: const Key('catalog-primary-action'),
        icon: LucideIcons600.arrowRight,
        label: 'Open in Programs',
        onPressed: _busy ? null : () => _openImportedInPrograms(localTrack),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildSecondaryActions(
    BuildContext context, {
    required ProgramModel? program,
    required MarketplaceTrack? communityTrack,
    required ProgramModel? localTrack,
    required bool isAuthor,
    required bool isActiveOnThisTrack,
  }) {
    final colors = context.colors;
    final library = ref.read(libraryProvider).value;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (program != null)
          OutlinedButton.icon(
            key: const Key('catalog-clone-action'),
            icon: const Icon(LucideIcons600.copyPlus, size: 16),
            label: const Text('Clone & Customize'),
            onPressed: _busy ? null : () => _cloneAndCustomize(program, library),
          ),
        if (localTrack != null)
          OutlinedButton.icon(
            key: const Key('catalog-remove-action'),
            style: OutlinedButton.styleFrom(
              foregroundColor:
                  isActiveOnThisTrack ? colors.textMuted : colors.error,
              side: BorderSide(
                color: isActiveOnThisTrack
                    ? colors.border
                    : colors.error.withValues(alpha: 0.5),
              ),
            ),
            icon: Icon(
              LucideIcons600.trash2,
              size: 16,
              color: isActiveOnThisTrack ? colors.textMuted : colors.error,
            ),
            label: const Text('Remove'),
            onPressed: _busy ? null : () => _removeLocalTrack(localTrack),
          ),
        if (communityTrack != null && isAuthor)
          OutlinedButton.icon(
            key: const Key('catalog-unpublish-action'),
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.error,
              side: BorderSide(color: colors.error.withValues(alpha: 0.5)),
            ),
            icon: Icon(LucideIcons600.eyeOff, size: 16, color: colors.error),
            label: const Text('Unpublish'),
            onPressed: _busy
                ? null
                : () => _unpublishTrack(communityTrack, localTrack),
          ),
        if (communityTrack != null && !isAuthor)
          OutlinedButton.icon(
            key: const Key('catalog-report-action'),
            icon: const Icon(LucideIcons600.flag, size: 16),
            label: const Text('Report'),
            onPressed: _busy ? null : () => _reportTrack(communityTrack),
          ),
      ],
    );
  }
}

class _PreviewDayCard extends StatelessWidget {
  final DayModel day;
  final LibraryModel? library;

  const _PreviewDayCard({required this.day, required this.library});

  String _muscleLabel(String id) => library?.muscle(id)?.name ?? id;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final exercises = [for (final b in day.blocks) ...b.exercises];
    final minutes = day.estimatedDurationSeconds != null
        ? (day.estimatedDurationSeconds! / 60).round()
        : estimateWorkoutMinutes(day);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: ValueKey('catalog-day-${day.id}'),
              tilePadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              shape: const Border(),
              collapsedShape: const Border(),
              leading: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.surface,
                ),
                child: day.isRestDay
                    ? Icon(LucideIcons600.moon, size: 16, color: colors.textMuted)
                    : Text('${day.order}', style: AppText.metricTable),
              ),
              title: Text(day.name, style: textTheme.titleMedium),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      day.isRestDay
                          ? 'Rest day · recovery'
                          : '${exercises.length} exercises · ~$minutes min',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    if (day.muscles.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        day.muscles
                            .map((m) => _muscleLabel(m).toUpperCase())
                            .join('\u00a0· '),
                        style: AppText.labelUppercase.copyWith(
                          fontSize: 10,
                          letterSpacing: 1.4,
                          color: colors.accentText,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              children: [
                if (day.isRestDay)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        day.instructions ?? 'Rest and recover before the next session.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  )
                else
                  for (final block in day.blocks) ...[
                    if (block.type != 'straight')
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 2),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            block.type.toUpperCase(),
                            style: AppText.labelUppercase.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                      ),
                    for (final e in block.exercises)
                      InkWell(
                        key: ValueKey('catalog-ex-${e.id}'),
                        onTap: e.libraryId == null
                            ? null
                            : () => showExerciseDetailSheet(
                                  context,
                                  e.libraryId!,
                                ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(e.name, style: textTheme.bodyMedium),
                              ),
                              Text(
                                e.prescription ?? '',
                                style: AppText.metricTable.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                              if (e.libraryId != null)
                                Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Icon(
                                    LucideIcons600.info,
                                    size: 16,
                                    color: colors.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hard sets per muscle per week against the 10-20 range the volume
/// research supports. Self-contained widget for Catalog track detail.
class WeeklySetsCard extends StatelessWidget {
  final ProgramModel program;
  final LibraryModel? library;

  const WeeklySetsCard({
    super.key,
    required this.program,
    required this.library,
  });

  static const _max = 30.0;
  static const _lo = 10.0;
  static const _hi = 20.0;

  String _muscleLabel(String id) => library?.muscle(id)?.name ?? id;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final order = [
      for (final m in library?.muscles ?? const <MuscleGroup>[]) m.id,
    ];
    final entries = program.weeklySets.entries.toList()
      ..sort((a, b) {
        final ai = order.indexOf(a.key);
        final bi = order.indexOf(b.key);
        return (ai < 0 ? 99 : ai).compareTo(bi < 0 ? 99 : bi);
      });
    final untrained = [
      for (final id in order)
        if (!program.weeklySets.containsKey(id) &&
            !const {'hips', 'traps', 'forearms', 'lower-back'}.contains(id))
          _muscleLabel(id),
    ];

    return AppCard(
      key: const Key('weeklySets'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ModuleHeader(
            'Weekly sets per muscle',
            subtitle: 'About 10 to 20 hard sets a week builds muscle well',
          ),
          const SizedBox(height: 14),
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  SizedBox(
                    width: 92,
                    child: Text(
                      _muscleLabel(entry.key),
                      style: textTheme.bodySmall,
                    ),
                  ),
                  Expanded(
                    child: SizedBox(
                      height: 14,
                      child: CustomPaint(
                        painter: _WeeklySetsBarPainter(
                          direct: entry.value.direct.toDouble(),
                          effective: entry.value.effective,
                          track: colors.surface,
                          band: colors.textMuted.withValues(alpha: 0.14),
                          directColor: colors.accent,
                          helperColor: colors.accent.withValues(alpha: 0.35),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(
                      _fmt(entry.value.effective),
                      textAlign: TextAlign.right,
                      style: AppText.metricTable.copyWith(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'The shaded band is 10 to 20 sets. Light bars are assisting sets, counted at half.',
            style: textTheme.bodySmall?.copyWith(color: colors.textMuted),
          ),
          if (untrained.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Not trained: ${untrained.join(', ')}.',
              key: const Key('untrained'),
              style: textTheme.bodySmall?.copyWith(color: colors.warning),
            ),
          ],
        ],
      ),
    );
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

class _WeeklySetsBarPainter extends CustomPainter {
  final double direct;
  final double effective;
  final Color track;
  final Color band;
  final Color directColor;
  final Color helperColor;

  _WeeklySetsBarPainter({
    required this.direct,
    required this.effective,
    required this.track,
    required this.band,
    required this.directColor,
    required this.helperColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    double x(double v) =>
        (v / WeeklySetsCard._max).clamp(0, 1) * size.width;
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      Paint()..color = track,
    );
    canvas.drawRect(
      Rect.fromLTRB(
        x(WeeklySetsCard._lo),
        0,
        x(WeeklySetsCard._hi),
        size.height,
      ),
      Paint()..color = band,
    );
    if (effective > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 2, x(effective), size.height - 4),
          radius,
        ),
        Paint()..color = helperColor,
      );
    }
    if (direct > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 2, x(direct.clamp(0, effective)), size.height - 4),
          radius,
        ),
        Paint()..color = directColor,
      );
    }
  }

  @override
  bool shouldRepaint(_WeeklySetsBarPainter old) =>
      old.direct != direct || old.effective != effective;
}

class _WeeksOverviewCard extends StatelessWidget {
  final List<WeekModel> weeks;
  const _WeeksOverviewCard({required this.weeks});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ModuleHeader(
            '${weeks.length}-week progression',
            subtitle: 'Overview of each week in this track',
          ),
          const SizedBox(height: 12),
          for (final week in weeks)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 28,
                    child: Text(
                      '${week.number}',
                      style: AppText.metricTable.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(week.title, style: textTheme.titleSmall),
                        if (week.focus != null && week.focus!.isNotEmpty)
                          Text(
                            week.focus!,
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                              height: 1.4,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ReportTrackDialog extends StatefulWidget {
  final String trackTitle;
  const _ReportTrackDialog({required this.trackTitle});

  @override
  State<_ReportTrackDialog> createState() => _ReportTrackDialogState();
}

class _ReportTrackDialogState extends State<_ReportTrackDialog> {
  MarketplaceReportReason _reason = MarketplaceReportReason.spam;
  final _detailsController = TextEditingController();

  @override
  void dispose() {
    _detailsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AlertDialog(
      title: Text('Report "${widget.trackTitle}"'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Choose why this track should be reviewed. Reported tracks are hidden from your feed.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            RadioGroup<MarketplaceReportReason>(
              groupValue: _reason,
              onChanged: (value) {
                if (value != null) setState(() => _reason = value);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final r in MarketplaceReportReason.values)
                    RadioListTile<MarketplaceReportReason>(
                      key: ValueKey('report-reason-${r.wireValue}'),
                      value: r,
                      title: Text(r.label),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('report-details-input'),
              controller: _detailsController,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Optional details',
                hintText: 'Add context for review...',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('report-submit-button'),
          style: FilledButton.styleFrom(backgroundColor: colors.error),
          onPressed: () => Navigator.pop(context, (
            reason: _reason,
            details: _detailsController.text.trim(),
          )),
          child: const Text('Submit report'),
        ),
      ],
    );
  }
}
