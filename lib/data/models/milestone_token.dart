import 'package:flutter/foundation.dart';

/// Fixed base workout-count milestones before the unbounded 50-workout cadence.
const List<int> baseWorkoutMilestones = [1, 5, 10, 25, 50, 75, 100];

/// Visual and progression tier for a Calibrated Foundry Plate token.
enum MilestoneTier { entry, foundation, veteran, centurion, master }

/// Immutable specification for a milestone reward token.
@immutable
class MilestoneTokenSpec {
  final int milestoneCount;
  final String code;
  final String title;
  final String subtitle;
  final String stampLabel;
  final MilestoneTier tier;
  final int boltCount;
  final int tickCount;
  final bool hasDoubleRim;
  final int masterRank;

  const MilestoneTokenSpec({
    required this.milestoneCount,
    required this.code,
    required this.title,
    required this.subtitle,
    required this.stampLabel,
    required this.tier,
    required this.boltCount,
    required this.tickCount,
    required this.hasDoubleRim,
    required this.masterRank,
  });

  bool get hasDashedHub => tier == MilestoneTier.veteran;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MilestoneTokenSpec &&
          runtimeType == other.runtimeType &&
          milestoneCount == other.milestoneCount &&
          code == other.code &&
          title == other.title &&
          subtitle == other.subtitle &&
          stampLabel == other.stampLabel &&
          tier == other.tier &&
          boltCount == other.boltCount &&
          tickCount == other.tickCount &&
          hasDoubleRim == other.hasDoubleRim &&
          masterRank == other.masterRank;

  @override
  int get hashCode => Object.hash(
    milestoneCount,
    code,
    title,
    subtitle,
    stampLabel,
    tier,
    boltCount,
    tickCount,
    hasDoubleRim,
    masterRank,
  );
}

/// Persisted milestone token earned by the user.
@immutable
class EarnedMilestoneToken {
  final MilestoneTokenSpec spec;
  final DateTime unlockedAt;
  final int workoutCountAtUnlock;
  final int? triggerSessionId;

  const EarnedMilestoneToken({
    required this.spec,
    required this.unlockedAt,
    required this.workoutCountAtUnlock,
    this.triggerSessionId,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EarnedMilestoneToken &&
          runtimeType == other.runtimeType &&
          spec == other.spec &&
          unlockedAt == other.unlockedAt &&
          workoutCountAtUnlock == other.workoutCountAtUnlock &&
          triggerSessionId == other.triggerSessionId;

  @override
  int get hashCode => Object.hash(
    spec,
    unlockedAt,
    workoutCountAtUnlock,
    triggerSessionId,
  );
}

/// Snapshot of a user's workout count, unlocked plate tokens, and next target.
@immutable
class MilestoneCollectionState {
  final int totalWorkouts;
  final List<EarnedMilestoneToken> earnedTokens;
  final int nextTarget;

  const MilestoneCollectionState({
    required this.totalWorkouts,
    required this.earnedTokens,
    required this.nextTarget,
  });

  EarnedMilestoneToken? get highestEarned =>
      earnedTokens.isEmpty ? null : earnedTokens.last;

  int get workoutsRemaining => (nextTarget - totalWorkouts).clamp(0, nextTarget);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MilestoneCollectionState &&
          runtimeType == other.runtimeType &&
          totalWorkouts == other.totalWorkouts &&
          listEquals(earnedTokens, other.earnedTokens) &&
          nextTarget == other.nextTarget;

  @override
  int get hashCode =>
      Object.hash(totalWorkouts, Object.hashAll(earnedTokens), nextTarget);
}

/// Returns `true` iff [count] is a valid workout-count milestone
/// (`1, 5, 10, 25, 50, 75, 100`, or `150 + 50k` for `k >= 0`).
bool isWorkoutMilestone(int count) {
  if (baseWorkoutMilestones.contains(count)) return true;
  return count >= 150 && count % 50 == 0;
}

/// Returns all workout-count milestones `m <= totalWorkouts` in ascending order.
List<int> milestonesReachedForCount(int totalWorkouts) {
  if (totalWorkouts <= 0) return const [];
  final reached = <int>[
    for (final step in baseWorkoutMilestones)
      if (step <= totalWorkouts) step,
  ];
  for (var m = 150; m <= totalWorkouts; m += 50) {
    reached.add(m);
  }
  return reached;
}

/// Matches `nextWorkoutMilestone(int totalWorkouts)` progression exactly.
int nextMilestoneTarget(int totalWorkouts) {
  for (final step in baseWorkoutMilestones) {
    if (totalWorkouts < step) return step;
  }
  return (totalWorkouts ~/ 50 + 1) * 50;
}

/// Deterministic Calibrated Foundry Plate specification for [milestoneCount].
///
/// Throws [ArgumentError] if [milestoneCount] is not a valid milestone.
MilestoneTokenSpec specForMilestone(int milestoneCount) {
  if (!isWorkoutMilestone(milestoneCount)) {
    throw ArgumentError.value(
      milestoneCount,
      'milestoneCount',
      'Not a valid workout milestone (expected 1, 5, 10, 25, 50, 75, 100, or 150 + 50k)',
    );
  }

  switch (milestoneCount) {
    case 1:
      return const MilestoneTokenSpec(
        milestoneCount: 1,
        code: 'plate_1',
        title: 'Collar Pin',
        subtitle: 'First session on the bar',
        stampLabel: '01',
        tier: MilestoneTier.entry,
        boltCount: 0,
        tickCount: 0,
        hasDoubleRim: false,
        masterRank: 0,
      );
    case 5:
      return const MilestoneTokenSpec(
        milestoneCount: 5,
        code: 'plate_5',
        title: 'Change Plate',
        subtitle: 'Five sessions logged',
        stampLabel: '05',
        tier: MilestoneTier.entry,
        boltCount: 2,
        tickCount: 0,
        hasDoubleRim: false,
        masterRank: 0,
      );
    case 10:
      return const MilestoneTokenSpec(
        milestoneCount: 10,
        code: 'plate_10',
        title: 'Ten Plate',
        subtitle: 'Double digits under load',
        stampLabel: '10',
        tier: MilestoneTier.foundation,
        boltCount: 3,
        tickCount: 12,
        hasDoubleRim: false,
        masterRank: 0,
      );
    case 25:
      return const MilestoneTokenSpec(
        milestoneCount: 25,
        code: 'plate_25',
        title: 'Quarter-Century',
        subtitle: '25 sessions of showing up',
        stampLabel: '25',
        tier: MilestoneTier.foundation,
        boltCount: 4,
        tickCount: 16,
        hasDoubleRim: false,
        masterRank: 0,
      );
    case 50:
      return const MilestoneTokenSpec(
        milestoneCount: 50,
        code: 'plate_50',
        title: 'Fifty Iron',
        subtitle: 'Half-century in the log',
        stampLabel: '50',
        tier: MilestoneTier.veteran,
        boltCount: 6,
        tickCount: 24,
        hasDoubleRim: false,
        masterRank: 0,
      );
    case 75:
      return const MilestoneTokenSpec(
        milestoneCount: 75,
        code: 'plate_75',
        title: 'Heavy Iron',
        subtitle: '75 workouts completed',
        stampLabel: '75',
        tier: MilestoneTier.veteran,
        boltCount: 8,
        tickCount: 32,
        hasDoubleRim: false,
        masterRank: 0,
      );
    case 100:
      return const MilestoneTokenSpec(
        milestoneCount: 100,
        code: 'plate_100',
        title: 'Centurion Plate',
        subtitle: 'Triple-digit consistency',
        stampLabel: '100',
        tier: MilestoneTier.centurion,
        boltCount: 10,
        tickCount: 40,
        hasDoubleRim: true,
        masterRank: 0,
      );
    default:
      final masterRank = (milestoneCount - 100) ~/ 50;
      return MilestoneTokenSpec(
        milestoneCount: milestoneCount,
        code: 'plate_$milestoneCount',
        title: 'Master Plate · $milestoneCount',
        subtitle: '$milestoneCount workouts in the foundry',
        stampLabel: '$milestoneCount',
        tier: MilestoneTier.master,
        boltCount: 12,
        tickCount: 48,
        hasDoubleRim: true,
        masterRank: masterRank,
      );
  }
}

/// Returns upcoming unreached specs from [baseWorkoutMilestones] plus
/// `nextMilestoneTarget(state.totalWorkouts)`, excluding any milestone already
/// present in `state.earnedTokens`.
List<MilestoneTokenSpec> upcomingMilestonesFor(MilestoneCollectionState state) {
  final earnedCounts = {
    for (final token in state.earnedTokens) token.spec.milestoneCount,
  };
  final candidates = <int>{
    ...baseWorkoutMilestones,
    nextMilestoneTarget(state.totalWorkouts),
  }.where((count) => !earnedCounts.contains(count)).toList()
    ..sort();
  return [for (final count in candidates) specForMilestone(count)];
}
