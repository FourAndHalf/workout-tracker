import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/repositories/milestone_token_repository.dart';
import 'package:fitness_tracker/data/repositories/workout_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Future<int> _insertSession(
  AppDatabase db, {
  required String dayName,
  required DateTime startedAt,
  DateTime? finishedAt,
}) {
  return db.into(db.workoutSessions).insert(
    WorkoutSessionsCompanion.insert(
      programId: 'split-gym-ul-4',
      weekId: 'w1',
      dayId: 'd1',
      dayName: dayName,
      startedAt: Value(startedAt),
      finishedAt: Value(finishedAt),
    ),
  );
}

void main() {
  test('persists unlocked tokens across DB close and reopen on disk', () async {
    final tempDir = await Directory.systemTemp.createTemp('milestone_persist_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
    final dbFile = File(p.join(tempDir.path, 'fitness_tracker.sqlite'));

    final db1 = AppDatabase(NativeDatabase(dbFile));
    final insertedIds = <int>[];
    for (var i = 1; i <= 10; i++) {
      final start = DateTime(2026, 10, i, 8, 0, 0);
      final finish = DateTime(2026, 10, i, 8, 45, 0);
      insertedIds.add(
        await _insertSession(
          db1,
          dayName: 'Session $i',
          startedAt: start,
          finishedAt: finish,
        ),
      );
    }

    final repo1 = MilestoneTokenRepository(db1, WorkoutRepository(db1));
    final newlyUnlocked = await repo1.syncWithCompletedSessions();
    expect([for (final t in newlyUnlocked) t.spec.milestoneCount], [1, 5, 10]);
    expect(newlyUnlocked[0].triggerSessionId, insertedIds[0]);
    expect(newlyUnlocked[1].triggerSessionId, insertedIds[4]);
    expect(newlyUnlocked[2].triggerSessionId, insertedIds[9]);

    final savedTimestamps = [for (final t in newlyUnlocked) t.unlockedAt];
    await db1.close();

    // Simulate app restart by opening a fresh AppDatabase on the same file.
    final db2 = AppDatabase(NativeDatabase(dbFile));
    addTearDown(db2.close);
    final repo2 = MilestoneTokenRepository(db2, WorkoutRepository(db2));
    final persisted = await repo2.getEarnedTokens();

    expect([for (final t in persisted) t.spec.milestoneCount], [1, 5, 10]);
    expect([for (final t in persisted) t.unlockedAt], savedTimestamps);
    expect(persisted[0].workoutCountAtUnlock, 10);
    expect(persisted[2].triggerSessionId, insertedIds[9]);
  });

  test('syncWithCompletedSessions is idempotent and ignores incomplete sessions', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    var clock = DateTime(2026, 11, 1, 10, 0, 0);
    final repo = MilestoneTokenRepository(
      db,
      WorkoutRepository(db),
      now: () => clock,
    );

    // 5 completed sessions + 1 in-progress (finishedAt == null).
    for (var i = 1; i <= 5; i++) {
      final start = DateTime(2026, 10, i, 7, 0, 0);
      await _insertSession(
        db,
        dayName: 'Completed $i',
        startedAt: start,
        finishedAt: start.add(const Duration(minutes: 40)),
      );
    }
    await _insertSession(
      db,
      dayName: 'Active Incomplete',
      startedAt: DateTime(2026, 10, 6, 7, 0, 0),
      finishedAt: null,
    );

    final firstSync = await repo.syncWithCompletedSessions();
    expect([for (final t in firstSync) t.spec.milestoneCount], [1, 5]);

    clock = clock.add(const Duration(days: 7));
    final secondSync = await repo.syncWithCompletedSessions();
    expect(secondSync, isEmpty);

    final earned = await repo.getEarnedTokens();
    expect([for (final t in earned) t.spec.milestoneCount], [1, 5]);
    expect(earned[0].unlockedAt, firstSync[0].unlockedAt);
    expect(earned[1].unlockedAt, firstSync[1].unlockedAt);
    expect(earned[1].workoutCountAtUnlock, 5);
  });

  test('migrates schema v6 to v7, preserves sessions, and backfills milestone_tokens', () async {
    final tempDir = await Directory.systemTemp.createTemp('milestone_mig_v6_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
    final dbFile = File(p.join(tempDir.path, 'v6_upgrade.sqlite'));

    final v6Db = AppDatabase(
      NativeDatabase(
        dbFile,
        enableMigrations: false,
        setup: (rawDb) {
          rawDb.execute('''
            CREATE TABLE workout_sessions (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              program_id TEXT NOT NULL,
              week_id TEXT NOT NULL,
              day_id TEXT NOT NULL,
              day_name TEXT NOT NULL,
              started_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)),
              finished_at INTEGER NULL,
              notes TEXT NULL
            );
          ''');
          for (var i = 1; i <= 5; i++) {
            final startSec =
                DateTime(2026, 9, i, 8, 0, 0).millisecondsSinceEpoch ~/ 1000;
            rawDb.execute(
              'INSERT INTO workout_sessions '
              '(program_id, week_id, day_id, day_name, started_at, finished_at) '
              "VALUES ('p1', 'w1', 'd$i', 'Legacy Day $i', ?, ?)",
              [startSec, startSec + 2700],
            );
          }
          rawDb.execute('PRAGMA user_version = 6;');
        },
      ),
    );
    await v6Db.customSelect('SELECT COUNT(*) AS c FROM workout_sessions').get();
    await v6Db.close();

    // Open with migrations enabled -> upgrades v6 to v7.
    final v7Db = AppDatabase(NativeDatabase(dbFile));
    addTearDown(v7Db.close);

    final versionRow = await v7Db.customSelect('PRAGMA user_version').getSingle();
    expect(versionRow.data['user_version'], v7Db.schemaVersion);

    final tokenColumns = await v7Db
        .customSelect("PRAGMA table_info('milestone_tokens')")
        .get();
    expect(
      tokenColumns.map((row) => row.data['name']).toList(),
      containsAll([
        'milestone_count',
        'token_code',
        'title',
        'unlocked_at',
        'workout_count_at_unlock',
        'trigger_session_id',
      ]),
    );

    final workoutRepo = WorkoutRepository(v7Db);
    final sessions = await workoutRepo.getCompletedSessions();
    expect(sessions, hasLength(5));

    final tokenRepo = MilestoneTokenRepository(v7Db, workoutRepo);
    final collection = await tokenRepo.loadCollection();
    expect(collection.totalWorkouts, 5);
    expect(
      [for (final t in collection.earnedTokens) t.spec.milestoneCount],
      [1, 5],
    );
    expect(collection.nextTarget, 10);
  });

  test('clearUserDataSince preserves unlocked tokens while clearUserData clears them', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final workoutRepo = WorkoutRepository(db);
    final tokenRepo = MilestoneTokenRepository(db, workoutRepo);

    // 3 older sessions (Oct) + 3 newer sessions (Nov).
    for (var i = 1; i <= 3; i++) {
      final start = DateTime(2026, 10, i, 9, 0, 0);
      await _insertSession(
        db,
        dayName: 'Oct $i',
        startedAt: start,
        finishedAt: start.add(const Duration(minutes: 45)),
      );
    }
    for (var i = 1; i <= 3; i++) {
      final start = DateTime(2026, 11, i, 9, 0, 0);
      await _insertSession(
        db,
        dayName: 'Nov $i',
        startedAt: start,
        finishedAt: start.add(const Duration(minutes: 45)),
      );
    }

    final beforeClear = await tokenRepo.loadCollection();
    expect(beforeClear.totalWorkouts, 6);
    expect(
      [for (final t in beforeClear.earnedTokens) t.spec.milestoneCount],
      [1, 5],
    );

    // Partial clear removes November sessions, leaving 3 completed sessions.
    await db.clearUserDataSince(DateTime(2026, 11, 1, 0, 0, 0));

    final afterPartialClear = await tokenRepo.loadCollection();
    expect(afterPartialClear.totalWorkouts, 3);
    expect(
      [for (final t in afterPartialClear.earnedTokens) t.spec.milestoneCount],
      [1, 5],
    );

    // Full clear removes all user data including milestoneTokens.
    await db.clearUserData();
    final afterFullClear = await tokenRepo.getEarnedTokens();
    expect(afterFullClear, isEmpty);
    expect(await workoutRepo.getCompletedSessions(), isEmpty);
  });

  test('handles 0 completed workouts cleanly', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final tokenRepo = MilestoneTokenRepository(db, WorkoutRepository(db));
    expect(await tokenRepo.syncWithCompletedSessions(), isEmpty);
    final collection = await tokenRepo.loadCollection();
    expect(collection.totalWorkouts, 0);
    expect(collection.earnedTokens, isEmpty);
    expect(collection.nextTarget, 1);
  });

  test('concurrent syncWithCompletedSessions calls do not fail or duplicate rows', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    for (var i = 1; i <= 5; i++) {
      final start = DateTime(2026, 10, i, 8, 0, 0);
      await _insertSession(
        db,
        dayName: 'Concurrent $i',
        startedAt: start,
        finishedAt: start.add(const Duration(minutes: 40)),
      );
    }

    final tokenRepo = MilestoneTokenRepository(db, WorkoutRepository(db));
    final results = await Future.wait([
      tokenRepo.syncWithCompletedSessions(),
      tokenRepo.syncWithCompletedSessions(),
      tokenRepo.syncWithCompletedSessions(),
    ]);

    final totalMintedAcrossCalls = results.fold<int>(
      0,
      (sum, list) => sum + list.length,
    );
    expect(totalMintedAcrossCalls, 2);
    final persisted = await tokenRepo.getEarnedTokens();
    expect([for (final t in persisted) t.spec.milestoneCount], [1, 5]);
  });

  test('clearUserDataSince followed by new workouts does not re-mint previously earned milestone', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final workoutRepo = WorkoutRepository(db);
    final tokenRepo = MilestoneTokenRepository(db, workoutRepo);

    // Log 5 sessions -> unlocks [1, 5].
    for (var i = 1; i <= 5; i++) {
      final start = DateTime(2026, i <= 2 ? 10 : 11, i, 9, 0, 0);
      await _insertSession(
        db,
        dayName: 'Initial $i',
        startedAt: start,
        finishedAt: start.add(const Duration(minutes: 45)),
      );
    }
    final initial = await tokenRepo.syncWithCompletedSessions();
    expect([for (final t in initial) t.spec.milestoneCount], [1, 5]);
    final original5UnlockedAt = initial[1].unlockedAt;
    final original5SessionId = initial[1].triggerSessionId;

    // Partial clear removes the 3 Nov sessions -> 2 sessions remain, [1, 5] stay earned.
    await db.clearUserDataSince(DateTime(2026, 11, 1, 0, 0, 0));

    // Log 3 new sessions to reach 5 completed sessions again.
    for (var i = 10; i <= 12; i++) {
      final start = DateTime(2026, 11, i, 9, 0, 0);
      await _insertSession(
        db,
        dayName: 'Rebuilt $i',
        startedAt: start,
        finishedAt: start.add(const Duration(minutes: 45)),
      );
    }
    final resyncAt5 = await tokenRepo.syncWithCompletedSessions();
    expect(resyncAt5, isEmpty);

    final earnedAt5 = await tokenRepo.getEarnedTokens();
    expect([for (final t in earnedAt5) t.spec.milestoneCount], [1, 5]);
    expect(earnedAt5[1].unlockedAt, original5UnlockedAt);
    expect(earnedAt5[1].triggerSessionId, original5SessionId);

    // Log 5 more sessions -> reaches 10 total and mints only [10].
    for (var i = 13; i <= 17; i++) {
      final start = DateTime(2026, 11, i, 9, 0, 0);
      await _insertSession(
        db,
        dayName: 'Advance $i',
        startedAt: start,
        finishedAt: start.add(const Duration(minutes: 45)),
      );
    }
    final resyncAt10 = await tokenRepo.syncWithCompletedSessions();
    expect([for (final t in resyncAt10) t.spec.milestoneCount], [10]);
  });
}
