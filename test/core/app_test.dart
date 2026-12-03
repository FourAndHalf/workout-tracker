import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fitness_tracker/app.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/repositories/program_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'loads persisted startup settings without blocking app startup',
    () async {
      SharedPreferences.setMockInitialValues({
        'backup_first_launch_restore_check_done': true,
        'theme_mode': 'light',
        'selected_program_id': 'mobility-10min',
      });

      final config = await loadAppStartupConfig();

      expect(config.needsRestoreCheck, isFalse);
      expect(config.themeMode, ThemeMode.light);
      expect(config.selectedProgramId, 'mobility-10min');
    },
  );

  test(
    'fresh install starts with null selectedProgramId and 0 program rows',
    () async {
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = ProgramRepository(db);

      final config = await loadAppStartupConfig(programRepository: repo);

      expect(config.needsRestoreCheck, isTrue);
      expect(config.selectedProgramId, isNull);
      expect(await repo.getSavedTracks(), isEmpty);
      expect(await db.select(db.programs).get(), isEmpty);
    },
  );

  test(
    'legacy install with existing sessions reconciles active track once',
    () async {
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = ProgramRepository(db);

      await db.into(db.workoutSessions).insert(
        WorkoutSessionsCompanion.insert(
          programId: 'mobility-10min',
          weekId: 'mob-w1',
          dayId: 'mob-w1-routine',
          dayName: 'Daily Routine',
          startedAt: Value(DateTime(2026, 5, 1)),
          finishedAt: Value(DateTime(2026, 5, 1, 0, 15)),
        ),
      );

      final config = await loadAppStartupConfig(programRepository: repo);
      expect(config.selectedProgramId, 'mobility-10min');

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool(ProgramRepository.legacyReconciliationDoneKey),
        isTrue,
      );

      // Deleting the last track does not re-enroll on next startup.
      await repo.deleteSavedTrack('mobility-10min');
      await prefs.remove('selected_program_id');
      final nextConfig = await loadAppStartupConfig(programRepository: repo);
      expect(nextConfig.selectedProgramId, isNull);
      expect(await repo.getSavedTracks(), isEmpty);
    },
  );
}
