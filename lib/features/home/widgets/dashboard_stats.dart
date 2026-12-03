import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/day_app_bar.dart';
import '../../../core/widgets/ledger.dart';
import '../../../core/widgets/plate_token.dart';
import '../../../data/models/milestone_token.dart';
import '../home_providers.dart';

/// The dashboard below the "Today" hero: a minimal KPI strip (streak and
/// weekly sessions), consistency, recent personal records, and the next
/// milestone.
class DashboardStats extends StatelessWidget {
  final DashboardAnalytics data;
  final DateTime now;
  final MilestoneCollectionState? milestoneState;

  const DashboardStats({
    super.key,
    required this.data,
    required this.now,
    this.milestoneState,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveMilestoneState =
        milestoneState ?? _fallbackMilestoneState(data.totalWorkouts, now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _KpiStrip(data: data),
        const SizedBox(height: _gutter),
        _ConsistencyModule(data: data, now: now),
        const SizedBox(height: _gutter),
        _RecordsModule(data: data),
        const SizedBox(height: _gutter),
        _MilestoneModule(state: effectiveMilestoneState),
      ],
    );
  }

  static MilestoneCollectionState _fallbackMilestoneState(
    int totalWorkouts,
    DateTime now,
  ) {
    final reached = milestonesReachedForCount(totalWorkouts);
    return MilestoneCollectionState(
      totalWorkouts: totalWorkouts,
      earnedTokens: [
        for (final count in reached)
          EarnedMilestoneToken(
            spec: specForMilestone(count),
            unlockedAt: now,
            workoutCountAtUnlock: totalWorkouts,
          ),
      ],
      nextTarget: nextWorkoutMilestone(totalWorkouts),
    );
  }
}

const _gutter = 14.0;

/// `12,345` style digit grouping.
String groupThousands(num value) {
  final digits = value.round().abs().toString();
  final buffer = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// Volume in kg, compacted to tonnes past 10 t.
String compactKg(double kg) => kg >= 10000
    ? '${(kg / 1000).toStringAsFixed(1)}t'
    : '${groupThousands(kg)} kg';

String _kg(double kg) =>
    '${kg == kg.roundToDouble() ? kg.toStringAsFixed(0) : kg.toStringAsFixed(1)} kg';

/// Percentage change against last week (to date), or null when there is no
/// baseline.
int? volumeTrend(double thisWeek, double lastWeek) =>
    lastWeek <= 0 ? null : ((thisWeek - lastWeek) / lastWeek * 100).round();

/// One short, contextual sentence to keep the user on track.
String dashboardNudge(DashboardAnalytics data) {
  const goal = DashboardAnalytics.weeklyGoal;
  final since = data.daysSinceLastWorkout;
  if (since == null) {
    return 'Every streak starts with day one. Log your first workout.';
  }
  if (data.trainedToday) {
    return 'Nice work today. Refuel and recover.';
  }
  if (data.workoutsThisWeek >= goal) {
    return 'Weekly goal met. Anything extra is a bonus.';
  }
  if (data.currentStreak > 0) {
    return 'Train today to keep your ${data.currentStreak}-day streak alive.';
  }
  if (since >= 3) {
    return "It's been $since days. A short session still counts.";
  }
  final left = goal - data.workoutsThisWeek;
  return '$left more ${left == 1 ? 'workout' : 'workouts'} to hit your weekly goal.';
}

class _KpiStrip extends StatelessWidget {
  final DashboardAnalytics data;

  const _KpiStrip({required this.data});

  @override
  Widget build(BuildContext context) {
    final divider = context.colors.divider;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(
              child: _KpiTile(
                label: 'Streak',
                value:
                    '${data.currentStreak} ${data.currentStreak == 1 ? 'day' : 'days'}',
                caption: 'Best ${data.bestStreak}',
              ),
            ),
            VerticalDivider(width: 33, thickness: 1, color: divider),
            Expanded(
              child: _KpiTile(
                label: 'Sessions',
                value: '${data.workoutsThisWeek}/${DashboardAnalytics.weeklyGoal}',
                caption: 'Weekly goal',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  final String label;
  final String value;
  final String? caption;

  const _KpiTile({
    required this.label,
    required this.value,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 6),
          Text(value, style: AppText.metricCard),
          if (caption != null) ...[
            const SizedBox(height: 6),
            Text(
              caption!,
              style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConsistencyModule extends StatelessWidget {
  final DashboardAnalytics data;
  final DateTime now;

  const _ConsistencyModule({required this.data, required this.now});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final today = DateTime(now.year, now.month, now.day);
    final columns = <List<bool>>[];
    var trainedDays = 0;
    for (final start in data.weekStarts) {
      final column = <bool>[];
      for (var d = 0; d < 7; d++) {
        final day = DateTime(start.year, start.month, start.day + d);
        final trained = !day.isAfter(today) && data.trainingDays.contains(day);
        if (trained) trainedDays++;
        column.add(trained);
      }
      columns.add(column);
    }
    final weeksMet = (data.goalHitRate * data.weekStarts.length).round();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ModuleHeader(
            'Consistency',
            subtitle:
                '$trainedDays training days · goal met $weeksMet of ${data.weekStarts.length} weeks',
          ),
          const SizedBox(height: 16),
          if (columns.isNotEmpty)
            DotMatrix(
              columns: columns,
              dot: 10,
              gap: 5,
              highlightColumn: columns.length - 1,
            ),
          const SizedBox(height: 4),
          Text(
            'Each column is a week, Monday at the top.',
            style: textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordsModule extends StatelessWidget {
  final DashboardAnalytics data;

  const _RecordsModule({required this.data});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final records = data.personalRecords;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ModuleHeader('Personal records', subtitle: 'Last 30 days'),
          const SizedBox(height: 8),
          if (records.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                data.topExerciseName == null
                    ? 'Beat a previous best weight and it will show up here.'
                    : 'Heaviest lift this week: ${data.topExerciseName} at ${_kg(data.topExerciseWeight!)}. Beat a previous best to set a record.',
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            )
          else
            for (var i = 0; i < records.length; i++) ...[
              if (i > 0) Divider(indent: 48, color: colors.divider),
              SizedBox(
                height: 56,
                child: Row(
                  children: [
                    const IconChip(LucideIcons600.trophy),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            records[i].exerciseName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            'Was ${_kg(records[i].previousBest)} · ${shortDateLabel(records[i].achievedAt)}',
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _kg(records[i].weight),
                          style: AppText.metricTable,
                        ),
                        const SizedBox(height: 2),
                        DeltaPill(
                          1,
                          label: _kg(
                            records[i].weight - records[i].previousBest,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }
}

/// The screen's one champagne element: progress to the next total-workout
/// milestone and a compact strip of earned Calibrated Foundry Plate tokens.
class _MilestoneModule extends StatelessWidget {
  final MilestoneCollectionState state;

  const _MilestoneModule({required this.state});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final totalWorkouts = state.totalWorkouts;
    final target = state.nextTarget;
    final left = state.workoutsRemaining;
    final earnedTokens = state.earnedTokens;
    final earnedCount = earnedTokens.length;
    final latestTokens = earnedCount > 5
        ? earnedTokens.sublist(earnedCount - 5)
        : earnedTokens;
    final overflowCount = earnedCount > 5 ? earnedCount - 5 : 0;

    return Semantics(
      button: true,
      label: 'Open Milestone Vault',
      child: AppCard(
        onTap: () => context.push('/tokens'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Next milestone', style: textTheme.titleMedium),
                ),
                StatusBadge(
                  '$target ${target == 1 ? 'workout' : 'workouts'}',
                  icon: LucideIcons600.award,
                  foreground: colors.tertiary,
                  background: colors.tertiaryContainer,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('$totalWorkouts', style: AppText.metricHero),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'workouts logged',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: target == 0
                    ? 0
                    : (totalWorkouts / target).clamp(0.0, 1.0),
                minHeight: 6,
                color: colors.tertiary,
                backgroundColor: colors.track,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$left to go',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                Text(
                  'Vault ($earnedCount) ›',
                  style: textTheme.labelMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
            Divider(height: 24, color: colors.divider),
            Text(
              'Earned tokens',
              style: textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            if (earnedTokens.isEmpty)
              Text(
                'Finish 1 workout to mint Collar Pin',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final token in latestTokens)
                    PlateTokenGraphic(
                      spec: token.spec,
                      size: 32,
                      unlocked: true,
                      useChampagneAccent: false,
                    ),
                  if (overflowCount > 0)
                    Container(
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: colors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '+$overflowCount',
                            style: AppText.metricDelta.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
