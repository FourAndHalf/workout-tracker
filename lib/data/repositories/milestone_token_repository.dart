import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../main.dart';
import '../database/app_database.dart';
import '../models/milestone_token.dart';
import 'workout_repository.dart';

/// Persists and backfills Calibrated Foundry Plate milestone tokens against
/// completed [WorkoutSessions].
class MilestoneTokenRepository {
  final AppDatabase db;
  final WorkoutRepository workoutRepo;
  final DateTime Function() _now;

  MilestoneTokenRepository(
    this.db,
    this.workoutRepo, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Transactionally and idempotently mints any newly reached milestone tokens
  /// based on completed workout sessions (sorted oldest-first by `startedAt`,
  /// `id`). Existing tokens are never duplicated, mutated, or revoked.
  Future<List<EarnedMilestoneToken>> syncWithCompletedSessions() async {
    return db.transaction(() async {
      final completedSessions =
          await (db.select(db.workoutSessions)
                ..where((s) => s.finishedAt.isNotNull())
                ..orderBy([
                  (s) => OrderingTerm.asc(s.startedAt),
                  (s) => OrderingTerm.asc(s.id),
                ]))
              .get();

      final totalWorkouts = completedSessions.length;
      final reached = milestonesReachedForCount(totalWorkouts);
      if (reached.isEmpty) return const [];

      final existingRows = await db.select(db.milestoneTokens).get();
      final existingCounts = {
        for (final row in existingRows) row.milestoneCount,
      };

      final newlyUnlocked = <EarnedMilestoneToken>[];
      for (final milestoneCount in reached) {
        if (existingCounts.contains(milestoneCount)) continue;

        final spec = specForMilestone(milestoneCount);
        final triggerSession =
            (milestoneCount >= 1 && milestoneCount <= completedSessions.length)
            ? completedSessions[milestoneCount - 1]
            : null;
        final unlockedAt =
            triggerSession?.finishedAt ??
            triggerSession?.startedAt ??
            _now();

        await db
            .into(db.milestoneTokens)
            .insert(
              MilestoneTokensCompanion.insert(
                milestoneCount: Value(milestoneCount),
                tokenCode: spec.code,
                title: spec.title,
                unlockedAt: Value(unlockedAt),
                workoutCountAtUnlock: totalWorkouts,
                triggerSessionId: Value(triggerSession?.id),
              ),
              mode: InsertMode.insertOrIgnore,
            );

        newlyUnlocked.add(
          EarnedMilestoneToken(
            spec: spec,
            unlockedAt: unlockedAt,
            workoutCountAtUnlock: totalWorkouts,
            triggerSessionId: triggerSession?.id,
          ),
        );
      }

      return newlyUnlocked;
    });
  }

  /// Returns all persisted milestone tokens sorted ascending by milestone count.
  Future<List<EarnedMilestoneToken>> getEarnedTokens() async {
    final rows =
        await (db.select(db.milestoneTokens)
              ..orderBy([(t) => OrderingTerm.asc(t.milestoneCount)]))
            .get();

    return [
      for (final row in rows)
        if (isWorkoutMilestone(row.milestoneCount))
          EarnedMilestoneToken(
            spec: specForMilestone(row.milestoneCount),
            unlockedAt: row.unlockedAt,
            workoutCountAtUnlock: row.workoutCountAtUnlock,
            triggerSessionId: row.triggerSessionId,
          ),
    ];
  }

  /// Syncs any newly reached milestones, then returns the full collection state.
  Future<MilestoneCollectionState> loadCollection() async {
    await syncWithCompletedSessions();
    final earnedTokens = await getEarnedTokens();
    final completedSessions = await workoutRepo.getCompletedSessions();
    final totalWorkouts = completedSessions.length;
    return MilestoneCollectionState(
      totalWorkouts: totalWorkouts,
      earnedTokens: earnedTokens,
      nextTarget: nextMilestoneTarget(totalWorkouts),
    );
  }
}

final milestoneTokenRepositoryProvider = Provider<MilestoneTokenRepository>((
  ref,
) {
  return MilestoneTokenRepository(
    ref.watch(databaseProvider),
    ref.watch(workoutRepositoryProvider),
  );
});
