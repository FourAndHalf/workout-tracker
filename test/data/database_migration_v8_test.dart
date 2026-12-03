import 'package:drift/native.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'v7 schema upgrades cleanly to v8 retaining all data and backfilling metadata',
    () async {
      final upgraded = AppDatabase(
        NativeDatabase.memory(
          setup: (rawDb) {
            rawDb.execute('''
              CREATE TABLE programs (
                id TEXT NOT NULL PRIMARY KEY,
                name TEXT NOT NULL,
                source_note TEXT NULL,
                json_data TEXT NOT NULL,
                created_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
              );
              CREATE TABLE workout_sessions (
                id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
                program_id TEXT NOT NULL,
                week_id TEXT NOT NULL,
                day_id TEXT NOT NULL,
                day_name TEXT NOT NULL,
                started_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
                finished_at INTEGER NULL,
                notes TEXT NULL
              );
              CREATE TABLE exercise_logs (
                id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
                session_id INTEGER NOT NULL REFERENCES workout_sessions(id),
                block_id TEXT NOT NULL,
                exercise_id TEXT NOT NULL,
                exercise_name TEXT NOT NULL,
                block_type TEXT NOT NULL,
                log_mode TEXT NOT NULL,
                set_number INTEGER NOT NULL,
                weight REAL NULL,
                reps INTEGER NULL,
                target_reps INTEGER NULL,
                hit_failure INTEGER NOT NULL DEFAULT 0,
                duration_seconds INTEGER NULL,
                distance_meters REAL NULL,
                notes TEXT NULL,
                logged_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
              );
              CREATE TABLE food_photos (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, file_path TEXT NOT NULL, thumbnail BLOB NULL, captured_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now')), meal_label TEXT NULL);
              CREATE TABLE daily_nutrition (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, analysis_json TEXT NULL, total_calories REAL NULL, protein_g REAL NULL, carbs_g REAL NULL, fat_g REAL NULL, analyzed_at INTEGER NULL, status TEXT NOT NULL DEFAULT 'pending');
              CREATE TABLE daily_nutrition_photos (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, daily_nutrition_id INTEGER NOT NULL REFERENCES daily_nutrition(id), file_path TEXT NOT NULL);
              CREATE TABLE supplement_intakes (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, supplement TEXT NOT NULL, taken_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now')));
              CREATE TABLE meal_plans (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, day_of_week INTEGER NOT NULL, meal_name TEXT NOT NULL, ingredients TEXT NOT NULL, calories REAL NOT NULL, protein_g REAL NOT NULL, carbs_g REAL NULL, fat_g REAL NOT NULL, video_url TEXT NULL);
              CREATE TABLE group_sync_outbox (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, local_session_id INTEGER NOT NULL, group_id TEXT NULL, payload_json TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending', attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT NULL, next_retry_at INTEGER NULL, created_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now')));
              CREATE TABLE crew_reaction_outbox (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, group_id TEXT NOT NULL, activity_id TEXT NOT NULL, emoji TEXT NOT NULL, desired_present INTEGER NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT NULL, created_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now')), UNIQUE(group_id, activity_id, emoji));
              CREATE TABLE crew_cache (cache_key TEXT NOT NULL PRIMARY KEY, json_data TEXT NOT NULL, updated_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now')));
              CREATE TABLE milestone_tokens (milestone_count INTEGER NOT NULL PRIMARY KEY, token_code TEXT NOT NULL, title TEXT NOT NULL, unlocked_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now')), workout_count_at_unlock INTEGER NOT NULL, trigger_session_id INTEGER NULL);

              INSERT INTO programs (id, name, json_data, created_at)
              VALUES
                ('ffts-4week', 'Strength & Hypertrophy', '{"programId":"ffts-4week","programName":"Strength & Hypertrophy","weeks":[]}', 1700000000),
                ('split-gym-full-3', 'Gym Full Body', '{"programId":"split-gym-full-3","programName":"Gym Full Body","category": "split","weeks":[]}', 1700000100),
                ('legacy-custom-1', 'My Legacy Custom', '{"programId":"legacy-custom-1","programName":"My Legacy Custom","weeks":[]}', 1700000200);

              INSERT INTO workout_sessions (id, program_id, week_id, day_id, day_name, started_at, finished_at)
              VALUES
                (1, 'ffts-4week', 'w1', 'w1-arms', 'Arms', 1700000500, 1700004100),
                (2, 'legacy-custom-1', 'w1', 'd1', 'Upper', 1700005000, 1700008600);

              INSERT INTO exercise_logs (session_id, block_id, exercise_id, exercise_name, block_type, log_mode, set_number, weight, reps)
              VALUES (1, 'b1', 'e1', 'Rope Extensions', 'restPause', 'cumulative', 1, 20.0, 30);

              INSERT INTO milestone_tokens (milestone_count, token_code, title, workout_count_at_unlock, trigger_session_id)
              VALUES (1, 'PLATE-001', 'First Session', 1, 1);

              PRAGMA user_version = 7;
            ''');
          },
        ),
      );
      addTearDown(upgraded.close);

      expect(
        (await upgraded.customSelect('PRAGMA user_version').getSingle())
            .data
            .values
            .single,
        8,
      );

      final programs = await upgraded.select(upgraded.programs).get();
      expect(programs, hasLength(3));

      final bundledProgram = programs.firstWhere((p) => p.id == 'ffts-4week');
      expect(bundledProgram.sourceType, 'bundled');
      expect(bundledProgram.trackKind, 'program');
      expect(bundledProgram.isRepeatingSplit, isFalse);
      expect(bundledProgram.isEnrolled, isTrue);
      expect(bundledProgram.localVersion, 1);
      expect(bundledProgram.updatedAt, isNotNull);

      final bundledSplit = programs.firstWhere(
        (p) => p.id == 'split-gym-full-3',
      );
      expect(bundledSplit.sourceType, 'bundled');
      expect(bundledSplit.trackKind, 'split');
      expect(bundledSplit.isRepeatingSplit, isFalse);

      final customTrack = programs.firstWhere(
        (p) => p.id == 'legacy-custom-1',
      );
      expect(customTrack.sourceType, 'custom');
      expect(customTrack.trackKind, 'program');
      expect(customTrack.isRepeatingSplit, isFalse);

      final sessions = await upgraded.select(upgraded.workoutSessions).get();
      expect(sessions, hasLength(2));
      expect(
        sessions.firstWhere((s) => s.id == 1).programName,
        'Strength & Hypertrophy',
      );
      expect(
        sessions.firstWhere((s) => s.id == 2).programName,
        'My Legacy Custom',
      );

      final logs = await upgraded.select(upgraded.exerciseLogs).get();
      expect(logs, hasLength(1));
      expect(logs.single.exerciseName, 'Rope Extensions');

      final tokens = await upgraded.select(upgraded.milestoneTokens).get();
      expect(tokens, hasLength(1));
      expect(tokens.single.tokenCode, 'PLATE-001');

      await upgraded
          .into(upgraded.marketplaceCache)
          .insert(
            MarketplaceCacheCompanion.insert(
              cacheKey: 'page_1',
              jsonData: '[]',
            ),
          );
      expect(
        await upgraded.select(upgraded.marketplaceCache).get(),
        hasLength(1),
      );

      await upgraded.clearUserData();
      expect(await upgraded.select(upgraded.programs).get(), hasLength(3));
      expect(await upgraded.select(upgraded.workoutSessions).get(), isEmpty);
      expect(await upgraded.select(upgraded.exerciseLogs).get(), isEmpty);
      expect(await upgraded.select(upgraded.milestoneTokens).get(), isEmpty);
      expect(await upgraded.select(upgraded.marketplaceCache).get(), isEmpty);
    },
  );
}
