import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:fitness_tracker/app.dart';
import 'package:fitness_tracker/core/theme/app_theme.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/library_model.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/data/repositories/backup_repository.dart';
import 'package:fitness_tracker/data/repositories/program_repository.dart';
import 'package:fitness_tracker/data/repositories/progress_repository.dart';
import 'package:fitness_tracker/data/repositories/supplement_repository.dart';
import 'package:fitness_tracker/data/repositories/workout_repository.dart';
import 'package:fitness_tracker/features/catalog/catalog_track_detail_screen.dart';
import 'package:fitness_tracker/features/explore/explore_providers.dart';
import 'package:fitness_tracker/features/history/history_screen.dart';
import 'package:fitness_tracker/features/history/session_detail_screen.dart';
import 'package:fitness_tracker/features/onboarding/restore_gate_screen.dart';
import 'package:fitness_tracker/features/program/builder/track_builder_state.dart';
import 'package:fitness_tracker/features/program/day_detail_screen.dart';
import 'package:fitness_tracker/features/program/program_list_screen.dart';
import 'package:fitness_tracker/features/program/program_providers.dart';
import 'package:fitness_tracker/main.dart';
import 'package:fitness_tracker/router.dart';
import 'package:fitness_tracker/services/backup_archive_service.dart';
import 'package:fitness_tracker/services/google_drive_backup_service.dart';
import 'package:fitness_tracker/services/marketplace_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _library = LibraryModel.fromJson(
  jsonDecode(File('assets/library/library.json').readAsStringSync())
      as Map<String, dynamic>,
);

class _FakeDriveService extends Mock implements GoogleDriveBackupService {
  final Map<String, Uint8List> archives = {};

  @override
  Future<bool> isSignedIn() async => true;

  @override
  Future<List<drive.File>> listBackups() async => [
    for (final id in archives.keys)
      drive.File(id: id, name: id, createdTime: DateTime.utc(2026, 5, 1)),
  ];

  @override
  Future<Uint8List> downloadBackup(String fileId) async => archives[fileId]!;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appRouter.go('/');
  });

  testWidgets(
    'Probe 1: fresh install -> create custom -> log workout -> delete last -> restart -> History renders snapshot',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      // 1. Fresh install startup config & reconciliation.
      final repo = ProgramRepository(db);
      final prefs = await SharedPreferences.getInstance();
      final startup1 = await loadAppStartupConfig(programRepository: repo);
      expect(startup1.selectedProgramId, isNull);
      expect(await repo.getSavedTracks(), isEmpty);

      // 2. Create custom track and select it.
      final custom = await repo.saveCustomTrack(
        ProgramModel(
          schemaVersion: 1,
          programId: 'custom-probe-1',
          programName: 'Custom Probe Split',
          isRepeatingSplit: true,
          trackKind: 'split',
          weeks: [
            WeekModel(
              number: 1,
              id: 'w1',
              title: 'Base Cycle',
              days: [
                DayModel(
                  id: 'd1',
                  name: 'Upper Probe',
                  order: 1,
                  blocks: [
                    BlockModel(
                      id: 'b1',
                      name: 'Main',
                      type: 'straight',
                      targetSets: 2,
                      exercises: [
                        ExerciseModel(
                          id: 'ex1',
                          order: 1,
                          name: 'Bench Press',
                          targetSets: 2,
                          logMode: 'weightReps',
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        bumpVersionIfExists: false,
      );
      await prefs.setString(selectedProgramPreferenceKey, custom.programId);

      // 3. Log a workout with snapshot metadata.
      final workoutRepo = WorkoutRepository(db);
      final sessionId = await workoutRepo.startSession(
        programId: custom.programId,
        weekId: 'w1',
        dayId: 'd1',
        dayName: 'Upper Probe',
        programName: custom.programName,
        weekTitle: 'Base Cycle',
        trackVersion: custom.localVersion,
        daySnapshotJson: jsonEncode(custom.weeks.first.days.first.toJson()),
      );
      await workoutRepo.logExerciseSet(
        sessionId: sessionId,
        blockId: 'b1',
        exerciseId: 'ex1',
        exerciseName: 'Bench Press',
        blockType: 'straight',
        logMode: 'weightReps',
        setNumber: 1,
        weight: 80,
        reps: 8,
      );
      await workoutRepo.finishSession(sessionId);

      // 4. Delete last track & clear preference.
      await repo.deleteSavedTrack(custom.programId);
      await prefs.remove(selectedProgramPreferenceKey);

      // 5. Simulate app restart: sentinel prevents re-enrollment into ffts-4week.
      final startup2 = await loadAppStartupConfig(programRepository: repo);
      expect(startup2.selectedProgramId, isNull);
      expect(await repo.getSavedTracks(), isEmpty);
      expect(await repo.getSavedTrackById('ffts-4week'), isNull);

      // 6. History & SessionDetail still render deleted track's programName & logged sets.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: HistoryScreen()),
        ),
      );
      await _settle(tester);
      expect(find.text('Upper Probe'), findsOneWidget);
      expect(find.textContaining('Custom Probe Split'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: SessionDetailScreen(sessionId: sessionId)),
        ),
      );
      await _settle(tester);
      expect(find.textContaining('Custom Probe Split'), findsOneWidget);
      expect(find.text('Bench Press'), findsOneWidget);
      expect(find.text('80'), findsOneWidget);
    },
  );

  testWidgets(
    'Probe 3: RestoreGateScreen restoring legacy v7 DB migrates to v8, reconciles track, and refreshes providers without stale state',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('probe3_restore_'),
      );
      addTearDown(() => dir!.delete(recursive: true));

      final v7OnlyFile = File('${dir!.path}/v7_clean.sqlite');
      final targetDbFile = File('${dir.path}/fitness_tracker.sqlite');
      final archiveService = BackupArchiveService();
      final driveService = _FakeDriveService();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.runAsync(() async {
        final v7Helper = NativeDatabase(
          v7OnlyFile,
          setup: (raw) {
            raw.execute('''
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
              VALUES (
                'legacy-custom-v7',
                'Restored Legacy Custom',
                '{"schemaVersion":1,"programId":"legacy-custom-v7","programName":"Restored Legacy Custom","weeks":[{"number":1,"id":"w1","title":"Week 1","days":[{"id":"d1","name":"Full Body","order":1,"blocks":[]}]}]}',
                1700000000
              );
              INSERT INTO workout_sessions (id, program_id, week_id, day_id, day_name, started_at, finished_at)
              VALUES (1, 'legacy-custom-v7', 'w1', 'd1', 'Full Body', 1700000500, 1700003500);
              INSERT INTO milestone_tokens (milestone_count, token_code, title, workout_count_at_unlock, trigger_session_id)
              VALUES (1, 'PLATE-001', 'First Session', 1, 1);
              PRAGMA user_version = 7;
            ''');
          },
        );
        await v7Helper.ensureOpen(_DummyQueryExecutorUser(7));
        await v7Helper.close();

        final seedDb = AppDatabase(NativeDatabase(targetDbFile));
        await seedDb.select(seedDb.programs).get();
        final archiveBytes = await archiveService.buildArchive(
          database: seedDb,
          databaseFile: v7OnlyFile,
          preferences: prefs,
          photoPaths: const [],
        );
        driveService.archives['v7-backup'] = archiveBytes;
        await seedDb.close();
      });

      final initialDb = AppDatabase(NativeDatabase(targetDbFile));
      final reopenedDb = AppDatabase(NativeDatabase(targetDbFile));
      var restoreCount = 0;

      var doneCalled = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) {
              final db = restoreCount == 0 ? initialDb : reopenedDb;
              restoreCount++;
              ref.onDispose(db.close);
              return db;
            }),
            backupRepositoryProvider.overrideWith((ref) async {
              final db = ref.watch(databaseProvider);
              return BackupRepository(
                database: db,
                databaseFile: targetDbFile,
                preferences: prefs,
                progressRepository: ProgressRepository(prefs),
                supplementRepository: SupplementRepository(prefs),
                archiveService: archiveService,
                driveService: driveService,
              );
            }),
          ],
          child: MaterialApp(
            home: RestoreGateScreen(onDone: () => doneCalled = true),
          ),
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('Sign in & Check for Backup'));
      await _settle(tester);
      expect(find.text('Restore this backup'), findsOneWidget);

      await tester.tap(find.text('Restore this backup'));
      await tester.pump();
      for (var i = 0; i < 60 && !doneCalled; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }

      // Debug if any error widget appeared on RestoreGateScreen.
      final errorTexts = find.textContaining('Something went wrong').evaluate();
      if (errorTexts.isNotEmpty) {
        fail('RestoreGateScreen errored: ${(errorTexts.first.widget as Text).data}');
      }
      expect(doneCalled, isTrue, reason: 'onDone was not called');
      expect(
        prefs.getBool(ProgramRepository.legacyReconciliationDoneKey),
        isTrue,
        reason: 'reconcileLegacyInstallIfNeeded did not complete',
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(RestoreGateScreen)),
      );
      expect(
        prefs.getString(selectedProgramPreferenceKey),
        'legacy-custom-v7',
      );
      expect(container.read(selectedProgramIdProvider), 'legacy-custom-v7');
      final restoredProgram = await tester.runAsync(
        () => container.read(currentProgramProvider.future),
      );
      expect(restoredProgram?.programName, 'Restored Legacy Custom');
      expect(
        prefs.getBool(ProgramRepository.legacyReconciliationDoneKey),
        isTrue,
      );
      final sessions = await tester.runAsync(
        () => reopenedDb.select(reopenedDb.workoutSessions).get(),
      );
      expect(sessions, hasLength(1));
      expect(sessions!.single.programName, 'Restored Legacy Custom');
      await tester.runAsync(() => reopenedDb.close());
    },
  );

  testWidgets(
    'Probe 4: repeating split cycle boundary with rest day, partial Cycle 2, and duplicate library exercises in same day',
    (tester) async {
      tester.view.physicalSize = const Size(430, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = ProgramRepository(db);
      final workoutRepo = WorkoutRepository(db);

      final squat = _library.exercises['Barbell_Squat']!;
      final exA = ExerciseDraft.fromLibrary(squat, order: 1, targetSets: 2);
      final exB = ExerciseDraft.fromLibrary(squat, order: 2, targetSets: 2);
      expect(exA.id, isNot(exB.id));
      expect(exA.libraryId, 'Barbell_Squat');
      expect(exB.libraryId, 'Barbell_Squat');

      final split = ProgramModel(
        schemaVersion: 1,
        programId: 'custom-cycle-dup',
        programName: 'Cycle & Dup Test',
        isRepeatingSplit: true,
        trackKind: 'split',
        weeks: [
          WeekModel(
            number: 1,
            id: 'w1',
            title: 'Base Cycle',
            days: [
              DayModel(
                id: 'd1',
                name: 'Legs A',
                order: 1,
                blocks: [
                  BlockModel(
                    id: 'b1',
                    name: 'Squat Pair',
                    type: 'straight',
                    targetSets: 2,
                    exercises: [
                      exA.toExerciseModel(order: 1),
                      exB.toExerciseModel(order: 2),
                    ],
                  ),
                ],
              ),
              DayModel(
                id: 'd-rest',
                name: 'Rest',
                order: 2,
                type: 'rest',
                blocks: const [],
              ),
              DayModel(
                id: 'd2',
                name: 'Upper B',
                order: 3,
                blocks: [
                  BlockModel(
                    id: 'b2',
                    name: 'Press',
                    type: 'straight',
                    targetSets: 1,
                    exercises: [
                      ExerciseModel(
                        id: 'ex-press',
                        order: 1,
                        name: 'OHP',
                        targetSets: 1,
                        logMode: 'weightReps',
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      await repo.saveCustomTrack(split, bumpVersionIfExists: false);

      // Edit track while preserving IDs.
      final editDraft = TrackDraft.fromProgram(
        (await repo.getSavedTrackById('custom-cycle-dup'))!,
        clone: false,
      );
      final edited = await repo.saveCustomTrack(
        editDraft.copyWith(programName: 'Cycle & Dup Edited').toProgramModel(_library),
      );
      expect(edited.weeks.first.days.first.id, 'd1');
      expect(edited.weeks.first.days.first.blocks.first.exercises[0].id, exA.id);
      expect(edited.weeks.first.days.first.blocks.first.exercises[1].id, exB.id);

      // Log Cycle 1 (d1, d2) + partial Cycle 2 (d1) -> Cycle 2, 1/2 done, next = d2.
      Future<void> complete(String dayId, DateTime at) async {
        final sid = await workoutRepo.startSession(
          programId: 'custom-cycle-dup',
          weekId: 'w1',
          dayId: dayId,
          dayName: dayId,
        );
        await (db.update(db.workoutSessions)..where((s) => s.id.equals(sid)))
            .write(WorkoutSessionsCompanion(startedAt: Value(at)));
        await workoutRepo.finishSession(sid);
      }

      await complete('d1', DateTime(2026, 2, 1));
      await complete('d2', DateTime(2026, 2, 2));
      await complete('d1', DateTime(2026, 2, 3));

      final sessions = await workoutRepo.getCompletedSessions();
      final snap = trackProgressFor(edited, sessions);
      expect(snap.cycleNumber, 2);
      expect(snap.completedDayIds, {'d1'});
      expect(snap.nextWorkout?.dayId, 'd2');

      // Verify DayDetailScreen logs sets for duplicate library exercises independently.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            libraryProvider.overrideWith((ref) async => _library),
            initialProgramIdProvider.overrideWithValue('custom-cycle-dup'),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const DayDetailScreen(
              programId: 'custom-cycle-dup',
              dayId: 'd1',
            ),
          ),
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('Start Legs A Workout'));
      await _settle(tester);

      // Tap the FIRST Log Set 1 button -> only first exercise logs set 1; second still shows Log Set 1.
      await tester.tap(find.text('Log Set 1').first);
      await _settle(tester);
      expect(find.text('Log Set 2'), findsOneWidget);
      expect(find.text('Log Set 1'), findsOneWidget);
    },
  );

  test(
    'Probe 5: 003_workout_marketplace.sql and MarketplaceService enforce tag limit, 256KB cap, published-only RPCs, and escaping',
    () async {
      final sql = File('supabase/migrations/003_workout_marketplace.sql')
          .readAsStringSync();
      expect(sql, contains("status in ('published', 'hidden', 'removed')"));
      expect(sql, contains('octet_length(payload_json::text) <= 262144'));
      expect(sql, contains('coalesce(array_length(tags, 1), 0) <= 10'));
      expect(sql, contains('v_track.author_id = v_uid'));
      expect(sql, contains('v_track.status <> \'published\''));
      expect(sql, contains('grant select on public.marketplace_tracks, public.marketplace_track_versions to anon, authenticated;'));

      final service = InMemoryMarketplaceService(initialUserId: 'author-1');
      await expectLater(
        () => service.publishTrack(
          authorDisplayName: 'Alex',
          title: 'Too Many Tags',
          trackKind: 'split',
          isRepeatingSplit: true,
          daysPerWeek: 3,
          durationWeeks: 1,
          tags: [for (var i = 1; i <= 11; i++) 'tag$i'],
          payloadJson: const {
            'weeks': [
              {'id': 'w1', 'days': []},
            ],
          },
          exerciseCount: 1,
        ),
        throwsA(isA<MarketplaceException>()),
      );
      expect(
        escapePostgrestFilterValue(r'a,b(c)%_d\e'),
        r'a\,b\(c\)\%\_d\\e',
      );
    },
  );

  group('Gate 2 regression tests', () {
    testWidgets(
      '[BUG-2] clearSelectedProgramIfMatches leaves selectedProgramIdProvider non-null after removing last track when initialProgramIdProvider was set',
      (tester) async {
      tester.view.physicalSize = const Size(430, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final programRepo = ProgramRepository(db);
      await tester.runAsync(
        () => programRepo.enrollBundledTrack('split-gym-full-3'),
      );

      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            libraryProvider.overrideWith((ref) async => _library),
            marketplaceServiceProvider.overrideWithValue(
              InMemoryMarketplaceService(),
            ),
            initialProgramIdProvider.overrideWithValue('split-gym-full-3'),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const CatalogTrackDetailScreen(
                  source: 'prebuilt',
                  trackId: 'split-gym-full-3',
                );
              },
            ),
          ),
        ),
      );
      await _settle(tester);

      await tester.tap(find.byKey(const Key('catalog-remove-action')));
      await _settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await _settle(tester);

      // Expected: selectedProgramIdProvider should be null when last track is removed.
      // Bug: clearSelectedProgramIfMatches calls ref.invalidate(selectedProgramIdProvider)
      // which reverts to initialProgramIdProvider ('split-gym-full-3')!
      expect(capturedRef.read(selectedProgramIdProvider), isNull);
    },
  );

    testWidgets(
      '[BUG-3] ProgramListScreen hides the 1 saved track chip in _TrackSwitcher when selectedProgramId is null',
      (tester) async {
        tester.view.physicalSize = const Size(430, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final repo = ProgramRepository(db);
        await tester.runAsync(() => repo.enrollBundledTrack('mobility-10min'));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              initialProgramIdProvider.overrideWithValue(null),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const ProgramListScreen(),
            ),
          ),
        );
        await _settle(tester);

        // ProgramListScreen renders _TrackSwitcher because savedTracks is non-empty,
        // but _TrackSwitcher checks `if (programs.length >= 2)` so the chip is hidden!
        expect(find.byKey(const ValueKey('track-mobility-10min')), findsOneWidget);
      },
    );
  });
}

class _DummyQueryExecutorUser extends QueryExecutorUser {
  @override
  final int schemaVersion;
  _DummyQueryExecutorUser(this.schemaVersion);

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}
