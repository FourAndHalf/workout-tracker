import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

import 'tables/programs.dart';
import 'tables/workout_sessions.dart';
import 'tables/exercise_logs.dart';
import 'tables/food_photos.dart';
import 'tables/daily_nutrition.dart';
import 'tables/supplement_intakes.dart';
import 'tables/meal_plans.dart';
import 'tables/group_sync_outbox.dart';
import 'tables/crew_reaction_outbox.dart';
import 'tables/crew_cache.dart';
import 'tables/milestone_tokens.dart';
import 'tables/marketplace_cache.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Programs,
    WorkoutSessions,
    ExerciseLogs,
    FoodPhotos,
    DailyNutrition,
    DailyNutritionPhotos,
    SupplementIntakes,
    MealPlans,
    GroupSyncOutbox,
    CrewReactionOutbox,
    CrewCache,
    MilestoneTokens,
    MarketplaceCache,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? e]) : super(e ?? _openConnection());

  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.createTable(supplementIntakes);
      if (from < 3) await m.createTable(mealPlans);
      if (from < 4) {
        await m.addColumn(exerciseLogs, exerciseLogs.distanceMeters);
      }
      if (from < 5) await m.createTable(groupSyncOutbox);
      if (from < 6) {
        await m.createTable(crewReactionOutbox);
        await m.createTable(crewCache);
        final columns = await customSelect(
          "PRAGMA table_info('group_sync_outbox')",
        ).get();
        final hasNextRetryAt = columns.any(
          (row) => row.data['name'] == 'next_retry_at',
        );
        if (!hasNextRetryAt) {
          await m.addColumn(groupSyncOutbox, groupSyncOutbox.nextRetryAt);
        }
      }
      if (from < 7) {
        await m.createTable(milestoneTokens);
      }
      if (from < 8) {
        final programCols = await _columnNames('programs');
        if (programCols.isEmpty) {
          await m.createTable(programs);
        } else {
          if (!programCols.contains('source_type')) {
            await m.addColumn(programs, programs.sourceType);
          }
          if (!programCols.contains('track_kind')) {
            await m.addColumn(programs, programs.trackKind);
          }
          if (!programCols.contains('is_repeating_split')) {
            await m.addColumn(programs, programs.isRepeatingSplit);
          }
          if (!programCols.contains('is_enrolled')) {
            await m.addColumn(programs, programs.isEnrolled);
          }
          if (!programCols.contains('local_version')) {
            await m.addColumn(programs, programs.localVersion);
          }
          if (!programCols.contains('source_track_id')) {
            await m.addColumn(programs, programs.sourceTrackId);
          }
          if (!programCols.contains('marketplace_track_id')) {
            await m.addColumn(programs, programs.marketplaceTrackId);
          }
          if (!programCols.contains('marketplace_version')) {
            await m.addColumn(programs, programs.marketplaceVersion);
          }
          if (!programCols.contains('author_user_id')) {
            await m.addColumn(programs, programs.authorUserId);
          }
          if (!programCols.contains('updated_at')) {
            await m.addColumn(programs, programs.updatedAt);
          }
        }

        final sessionCols = await _columnNames('workout_sessions');
        if (sessionCols.isEmpty) {
          await m.createTable(workoutSessions);
        } else {
          if (!sessionCols.contains('program_name')) {
            await m.addColumn(workoutSessions, workoutSessions.programName);
          }
          if (!sessionCols.contains('week_title')) {
            await m.addColumn(workoutSessions, workoutSessions.weekTitle);
          }
          if (!sessionCols.contains('track_version')) {
            await m.addColumn(workoutSessions, workoutSessions.trackVersion);
          }
          if (!sessionCols.contains('day_snapshot_json')) {
            await m.addColumn(
              workoutSessions,
              workoutSessions.daySnapshotJson,
            );
          }
        }

        final hasMarketplaceCache = (await customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'marketplace_cache'",
        ).get()).isNotEmpty;
        if (!hasMarketplaceCache) {
          await m.createTable(marketplaceCache);
        }

        await customStatement(
          'UPDATE programs SET updated_at = created_at WHERE updated_at IS NULL',
        );
        await customStatement('''
          UPDATE programs
          SET track_kind = 'split'
          WHERE id LIKE 'split-%'
            OR json_data LIKE '%"category":"split"%'
            OR json_data LIKE '%"category": "split"%'
        ''');
        await customStatement('''
          UPDATE programs
          SET source_type = CASE
            WHEN id IN (
              'ffts-4week',
              'mobility-10min',
              'badminton-mobility-strength-12wk',
              'endurance-run-8wk',
              'split-gym-full-3',
              'split-gym-ul-4',
              'split-gym-hybrid-5',
              'split-gym-ppl-6',
              'split-home-full-3',
              'split-home-ul-4',
              'split-home-ppl-6',
              'split-home-bodyweight-3'
            ) THEN 'bundled'
            ELSE 'custom'
          END
        ''');
        await customStatement('''
          UPDATE workout_sessions
          SET program_name = (
            SELECT name FROM programs WHERE programs.id = workout_sessions.program_id
          )
          WHERE program_name IS NULL
            AND EXISTS (
              SELECT 1 FROM programs WHERE programs.id = workout_sessions.program_id
            )
        ''');
      }
    },
  );

  Future<Set<String>> _columnNames(String tableName) async {
    final columns = await customSelect("PRAGMA table_info('$tableName')").get();
    return columns
        .map((row) => row.data['name'])
        .whereType<String>()
        .toSet();
  }

  Future<void> clearUserData() async {
    await transaction(() async {
      await delete(dailyNutritionPhotos).go();
      await delete(exerciseLogs).go();
      await delete(workoutSessions).go();
      await delete(foodPhotos).go();
      await delete(dailyNutrition).go();
      await delete(supplementIntakes).go();
      await delete(mealPlans).go();
      await delete(groupSyncOutbox).go();
      await delete(crewReactionOutbox).go();
      await delete(crewCache).go();
      await delete(milestoneTokens).go();
      await delete(marketplaceCache).go();
    });
  }

  Future<void> clearUserDataSince(DateTime since) async {
    await transaction(() async {
      final photos = await (select(
        foodPhotos,
      )..where((photo) => photo.capturedAt.isBiggerOrEqualValue(since))).get();
      final nutrition = await select(dailyNutrition).get();
      final nutritionIds = nutrition
          .where((row) {
            final analyzedAt = row.analyzedAt;
            if (analyzedAt != null) return !analyzedAt.isBefore(since);
            final date = DateTime.tryParse(row.date);
            return date != null && !date.isBefore(since);
          })
          .map((row) => row.id)
          .toList();
      final sessions =
          await (select(workoutSessions)..where(
                (session) => session.startedAt.isBiggerOrEqualValue(since),
              ))
              .get();
      final sessionIds = sessions.map((session) => session.id).toList();

      if (nutritionIds.isNotEmpty) {
        await (delete(
          dailyNutritionPhotos,
        )..where((row) => row.dailyNutritionId.isIn(nutritionIds))).go();
        await (delete(
          dailyNutrition,
        )..where((row) => row.id.isIn(nutritionIds))).go();
      }
      if (sessionIds.isNotEmpty) {
        await (delete(
          exerciseLogs,
        )..where((row) => row.sessionId.isIn(sessionIds))).go();
        await (delete(
          workoutSessions,
        )..where((row) => row.id.isIn(sessionIds))).go();
      }
      await (delete(
        exerciseLogs,
      )..where((row) => row.loggedAt.isBiggerOrEqualValue(since))).go();
      await (delete(
        foodPhotos,
      )..where((row) => row.id.isIn(photos.map((photo) => photo.id)))).go();
      final supplements = await select(supplementIntakes).get();
      final supplementIds = supplements
          .where((row) {
            final date = DateTime.tryParse(row.date);
            return date != null && !date.isBefore(since);
          })
          .map((row) => row.id)
          .toList();
      if (supplementIds.isNotEmpty) {
        await (delete(
          supplementIntakes,
        )..where((row) => row.id.isIn(supplementIds))).go();
      }
    });
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'fitness_tracker.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
