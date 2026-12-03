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
import '../../core/widgets/day_app_bar.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/ledger.dart';
import '../../core/widgets/tag_pill.dart';
import '../../data/models/program_model.dart';
import '../../main.dart';
import '../catalog/catalog_providers.dart';
import '../catalog/publish_track_sheet.dart';
import '../workout/providers/active_workout_session_notifier.dart';
import '../workout/start_workout.dart';
import 'program_providers.dart';

class ProgramListScreen extends ConsumerWidget {
  const ProgramListScreen({super.key});

  Future<void> _confirmRemoveTrack(
    BuildContext context,
    WidgetRef ref,
    ProgramModel program,
  ) async {
    final active = ref.read(activeWorkoutSessionProvider);
    if (active != null && active.programId == program.programId) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Finish or discard your active workout before removing this track.',
            ),
          ),
        );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.colors;
        return AlertDialog(
          title: Text('Remove "${program.programName}"?'),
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
    if (confirmed != true || !context.mounted) return;

    await ref
        .read(programRepositoryProvider)
        .deleteSavedTrack(program.programId);
    final remaining = await ref.read(programRepositoryProvider).getSavedTracks();
    if (ref.read(selectedProgramIdProvider) == program.programId) {
      await ref
          .read(selectedProgramIdProvider.notifier)
          .select(remaining.isNotEmpty ? remaining.first.programId : null);
    }
    invalidateCatalogAndProgramProviders(ref);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('Removed "${program.programName}".')),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final programAsync = ref.watch(currentProgramProvider);

    return Scaffold(
      appBar: const DayAppBar(title: 'Programs'),
      body: programAsync.when(
        data: (program) {
          if (program == null) {
            final savedTracks =
                ref.watch(availableProgramsProvider).value ??
                const <ProgramModel>[];
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                if (savedTracks.isNotEmpty) const _TrackSwitcher(),
                const EmptyState(
                  icon: LucideIcons600.calendarDays,
                  message: 'No workout track selected',
                  subtitle:
                      'Browse prebuilt programs and community splits, or create your own custom track.',
                ),
                AccentButton(
                  key: const ValueKey('empty-browse-catalog'),
                  icon: LucideIcons600.compass,
                  label: 'Browse Workouts & Splits',
                  onPressed: () => context.push('/catalog'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const ValueKey('empty-create-track'),
                  icon: const Icon(LucideIcons600.plus, size: 18),
                  label: const Text('Create Custom Track'),
                  onPressed: () => context.push('/track-builder'),
                ),
              ],
            );
          }

          if (program.weeks.isEmpty) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                const _TrackSwitcher(),
                EmptyState(
                  icon: LucideIcons600.calendarX,
                  message: 'This track has no weeks yet',
                  subtitle: 'Edit or choose another track to start training.',
                  actionLabel: program.sourceType == 'custom'
                      ? 'Edit Track'
                      : 'Browse Catalog',
                  onAction: () => context.push(
                    program.sourceType == 'custom'
                        ? '/track-builder/${program.programId}'
                        : '/catalog',
                  ),
                ),
              ],
            );
          }

          final sessionsAsync = ref.watch(completedWorkoutSessionsProvider);
          final sessions = sessionsAsync.value ?? const [];
          final progress = trackProgressFor(program, sessions);
          final week = program.weeks[progress.weekIndex];
          final completedDays = progress.completedDayIds;
          final colors = context.colors;
          final textTheme = Theme.of(context).textTheme;
          final nextDayId = progress.nextWorkout?.dayId;
          final active = ref.watch(activeWorkoutSessionProvider);
          final isCustom = program.sourceType == 'custom';
          final isRunningThisTrack = active?.programId == program.programId;
          // Rest days are listed but never counted or started.
          final trainingDays = week.trainingDays;
          final doneCount = trainingDays
              .where((day) => completedDays.contains(day.id))
              .length;
          final totalDays = trainingDays.length;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              const _TrackSwitcher(),
              AppCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            program.isRepeatingSplit
                                ? 'Cycle ${progress.cycleNumber} · Repeating split'
                                : 'Week ${week.number} of ${program.weeks.length}',
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          '$doneCount/$totalDays done',
                          style: AppText.metricTable.copyWith(fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(program.programName, style: textTheme.headlineSmall),
                    if (!program.isRepeatingSplit) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Week ${week.number}: "${week.title}"',
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ] else if (week.title.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        week.title,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                    if (week.focus != null && week.focus!.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        week.focus!,
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                    if (program.sourceNote != null &&
                        program.sourceNote!.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        program.sourceNote!,
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SegmentProgress(total: totalDays, filled: doneCount),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (isCustom)
                          OutlinedButton.icon(
                            key: const ValueKey('track-action-edit'),
                            icon: const Icon(LucideIcons600.pencil, size: 15),
                            label: const Text('Edit'),
                            onPressed: () {
                              if (isRunningThisTrack) {
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Finish or discard your active workout before editing this track.',
                                      ),
                                    ),
                                  );
                                return;
                              }
                              context.push(
                                '/track-builder/${program.programId}',
                              );
                            },
                          ),
                        OutlinedButton.icon(
                          key: const ValueKey('track-action-clone'),
                          icon: const Icon(LucideIcons600.copyPlus, size: 15),
                          label: const Text('Clone'),
                          onPressed: () => context.push(
                            '/track-builder?cloneFrom=${program.programId}',
                          ),
                        ),
                        if (isCustom)
                          OutlinedButton.icon(
                            key: const ValueKey('track-action-publish'),
                            icon: const Icon(LucideIcons600.globe, size: 15),
                            label: const Text('Publish'),
                            onPressed: () =>
                                showPublishTrackSheet(context, ref, program),
                          ),
                        OutlinedButton.icon(
                          key: const ValueKey('track-action-remove'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isRunningThisTrack
                                ? colors.textMuted
                                : colors.error,
                            side: BorderSide(
                              color: isRunningThisTrack
                                  ? colors.border
                                  : colors.error.withValues(alpha: 0.45),
                            ),
                          ),
                          icon: Icon(
                            LucideIcons600.trash2,
                            size: 15,
                            color: isRunningThisTrack
                                ? colors.textMuted
                                : colors.error,
                          ),
                          label: const Text('Remove'),
                          onPressed: () =>
                              _confirmRemoveTrack(context, ref, program),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              ModuleHeader(
                program.isRepeatingSplit
                    ? 'Repeating Training Cycle'
                    : 'Weekly Training Split',
                subtitle:
                    '$totalDays sessions · tap a day to preview, Start to train',
              ),
              const SizedBox(height: 12),
              for (final day in week.days)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _DayCard(
                    day: day,
                    isCompleted: completedDays.contains(day.id),
                    isToday: active == null && day.id == nextDayId,
                    isRunning:
                        active?.programId == program.programId &&
                        active?.dayId == day.id,
                    onTap: () => context.push(
                      '/programs/${program.programId}/${day.id}',
                    ),
                    onStart: () => startWorkoutAndOpen(
                      context,
                      ref,
                      programId: program.programId,
                      week: week,
                      day: day,
                    ),
                  ),
                ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) =>
            Center(child: Text('Error loading program: $err')),
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  final DayModel day;
  final bool isCompleted;
  final bool isToday;
  final bool isRunning;
  final VoidCallback onTap;
  final VoidCallback onStart;

  const _DayCard({
    required this.day,
    required this.isCompleted,
    required this.isToday,
    required this.isRunning,
    required this.onTap,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final exercises = day.blocks.fold<int>(
      0,
      (total, block) => total + block.exercises.length,
    );
    final minutes = estimateWorkoutMinutes(day);
    final emphasised = isToday || isRunning;

    final Widget trailing;
    if (day.isRestDay) {
      trailing = Icon(LucideIcons600.moon, size: 18, color: colors.textMuted);
    } else if (isRunning) {
      trailing = _PillButton(label: 'Resume', onPressed: onStart);
    } else if (isToday) {
      trailing = _PillButton(label: 'Start', onPressed: onStart);
    } else if (isCompleted) {
      trailing = StatusBadge(
        'Done',
        icon: LucideIcons600.check,
        foreground: colors.success,
        background: colors.successContainer,
      );
    } else {
      trailing = Icon(LucideIcons600.chevronRight, color: colors.textMuted);
    }

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      borderColor: emphasised ? colors.accent : null,
      borderWidth: emphasised ? 1.5 : 1,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: emphasised || isCompleted
                  ? colors.primary
                  : colors.surface,
            ),
            child: isCompleted && !emphasised
                ? Icon(LucideIcons600.check, size: 18, color: colors.onPrimary)
                : Text(
                    '${day.order}',
                    style: AppText.metricTable.copyWith(
                      color: emphasised ? colors.onPrimary : colors.textPrimary,
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        day.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium,
                      ),
                    ),
                    if (day.needsReview == true) ...[
                      const SizedBox(width: 8),
                      TagPill('Review', color: colors.warning),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  day.isRestDay
                      ? 'Rest day · nothing to log'
                      : '$exercises exercises · ~$minutes min',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _PillButton({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) => AccentButton(
    icon: LucideIcons600.play,
    label: label,
    compact: true,
    expand: false,
    onPressed: onPressed,
  );
}

/// Saved workout tracks as one row of chips alongside Browse and Create
/// actions. Each track keeps its own progress because sessions are filtered by
/// programId.
class _TrackSwitcher extends ConsumerWidget {
  const _TrackSwitcher();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(availableProgramsProvider).value;
    final selectedId = ref.watch(selectedProgramIdProvider);
    final currentProgram = ref.watch(currentProgramProvider).value;

    final trackMap = <String, ProgramModel>{
      for (final t in tracks ?? const <ProgramModel>[]) t.programId: t,
    };
    if (currentProgram != null && currentProgram.programId == selectedId) {
      trackMap.putIfAbsent(currentProgram.programId, () => currentProgram);
    }
    final programs = trackMap.values.toList();

    void select(String programId) {
      if (programId == selectedId) return;
      if (ref.read(activeWorkoutSessionProvider) != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Finish your active workout before switching.'),
          ),
        );
        return;
      }
      HapticFeedback.selectionClick();
      ref.read(selectedProgramIdProvider.notifier).select(programId);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ActionChip(
              key: const ValueKey('track-browse'),
              avatar: Icon(
                LucideIcons600.compass,
                size: 16,
                color: context.colors.textPrimary,
              ),
              label: const Text('Browse'),
              tooltip: 'Browse prebuilt and community tracks',
              onPressed: () => context.push('/catalog'),
            ),
            const SizedBox(width: 8),
            ActionChip(
              key: const ValueKey('track-create'),
              avatar: Icon(
                LucideIcons600.plus,
                size: 16,
                color: context.colors.textPrimary,
              ),
              label: const Text('Create'),
              tooltip: 'Create a custom track',
              onPressed: () => context.push('/track-builder'),
            ),
            if (programs.isNotEmpty) ...[
              const SizedBox(width: 8),
              for (final program in programs) ...[
                AccentChip(
                  key: ValueKey('track-${program.programId}'),
                  label: program.programName,
                  dense: true,
                  selected: program.programId == selectedId,
                  onTap: () => select(program.programId),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
