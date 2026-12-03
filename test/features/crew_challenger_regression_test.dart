import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions, Value;
import 'package:drift/native.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/crew_model.dart';
import 'package:fitness_tracker/data/repositories/crew_cache_repository.dart';
import 'package:fitness_tracker/data/repositories/workout_repository.dart';
import 'package:fitness_tracker/features/crew/crew_providers.dart';
import 'package:fitness_tracker/features/crew/crew_screen.dart';
import 'package:fitness_tracker/main.dart';
import 'package:fitness_tracker/services/connectivity_monitor.dart';
import 'package:fitness_tracker/services/crew_service.dart';
import 'package:fitness_tracker/services/crew_sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _ScriptedCrewService extends InMemoryCrewService {
  Future<void> Function(String activityId, String emoji, bool present)?
  onSetReaction;
  Future<List<CrewGroup>> Function()? onListMyGroups;
  Future<String> Function()? onEnsureSignedIn;
  Future<List<CrewActivity>> Function(String groupId)? onFetchFeed;

  int listMyGroupsCalls = 0;
  int ensureSignedInCalls = 0;

  _ScriptedCrewService({super.initialUserId});

  @override
  Future<String> ensureSignedIn() async {
    ensureSignedInCalls++;
    if (onEnsureSignedIn != null) {
      return onEnsureSignedIn!();
    }
    return super.ensureSignedIn();
  }

  @override
  Future<List<CrewGroup>> listMyGroups() async {
    listMyGroupsCalls++;
    if (onListMyGroups != null) {
      return onListMyGroups!();
    }
    return super.listMyGroups();
  }

  @override
  Future<List<CrewActivity>> fetchFeed(String groupId, {int limit = 40}) async {
    if (onFetchFeed != null) {
      return onFetchFeed!(groupId);
    }
    return super.fetchFeed(groupId, limit: limit);
  }

  @override
  Future<void> setReaction({
    required String activityId,
    required String emoji,
    required bool present,
  }) async {
    if (onSetReaction != null) {
      await onSetReaction!(activityId, emoji, present);
    }
    await super.setReaction(
      activityId: activityId,
      emoji: emoji,
      present: present,
    );
  }
}

void main() {
  late AppDatabase db;
  late WorkoutRepository workoutRepo;
  late _ScriptedCrewService crewService;
  late CrewCacheRepository cacheRepo;
  late FakeConnectivityMonitor connectivity;
  late DateTime currentNow;
  late CrewSyncService syncService;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    workoutRepo = WorkoutRepository(db);
    crewService = _ScriptedCrewService(initialUserId: 'user-alex');
    currentNow = DateTime(2026, 11, 1, 10, 0);
    cacheRepo = CrewCacheRepository(db, now: () => currentNow);
    connectivity = FakeConnectivityMonitor(initialOnline: true);
    syncService = CrewSyncService(
      db: db,
      crewService: crewService,
      cacheRepo: cacheRepo,
      connectivityMonitor: connectivity,
      now: () => currentNow,
      backoffPolicy: const RetryBackoffPolicy(
        initialDelay: Duration(seconds: 5),
        maxDelay: Duration(minutes: 5),
        maxTerminalAttempts: 4,
      ),
    );
  });

  tearDown(() async {
    syncService.dispose();
    connectivity.dispose();
    await db.close();
  });

  Future<(WorkoutSession, List<ExerciseLog>)> logWorkout(String dayName) async {
    final sessionId = await workoutRepo.startSession(
      programId: 'split-gym-ul-4',
      weekId: 'w1',
      dayId: 'd1',
      dayName: dayName,
    );
    await workoutRepo.logExerciseSet(
      sessionId: sessionId,
      blockId: 'b1',
      exerciseId: 'squat',
      exerciseName: 'Squat',
      blockType: 'straight',
      logMode: 'weightReps',
      setNumber: 1,
      weight: 120,
      reps: 5,
    );
    await workoutRepo.finishSession(sessionId);
    final sessions = await workoutRepo.getCompletedSessions();
    final session = sessions.firstWhere((s) => s.id == sessionId);
    final logs = await workoutRepo.getLogsForSession(sessionId);
    return (session, logs);
  }

  group('CrewSyncService regression tests', () {
    test(
      'mid-flight reaction toggle for same (activityId, emoji) is preserved across in-flight delete',
      () async {
        final group = await crewService.createGroup(
          name: 'Crew',
          displayName: 'Alex',
        );
        final (s0, l0) = await logWorkout('Upper');
        await crewService.publishActivity(
          groupId: group.id,
          displayName: 'Alex',
          payload: WorkoutActivityPayload.fromSessionLogs(
            session: s0,
            logs: l0,
            programName: 'Strength',
            streakDays: 1,
          ),
        );
        final actId = (await crewService.fetchFeed(group.id)).first.id;
        await cacheRepo.saveFeed(
          group.id,
          await crewService.fetchFeed(group.id),
        );

        final inFlightStarted = Completer<void>();
        final allowInFlightFinish = Completer<void>();
        var callNum = 0;
        crewService.onSetReaction = (id, emoji, present) async {
          callNum++;
          if (callNum == 1) {
            inFlightStarted.complete();
            await allowInFlightFinish.future;
          }
        };

        await syncService.enqueueReaction(
          groupId: group.id,
          activityId: actId,
          emoji: '🔥',
          desiredPresent: true,
          flushImmediately: false,
        );
        final flushFuture = syncService.flushPending(scheduleRetries: false);
        await inFlightStarted.future;

        // Toggle OFF mid-flight (updates same SQLite row via DoUpdate).
        currentNow = currentNow.add(const Duration(milliseconds: 50));
        await syncService.enqueueReaction(
          groupId: group.id,
          activityId: actId,
          emoji: '🔥',
          desiredPresent: false,
          flushImmediately: false,
        );
        final secondFlush = syncService.flushPending(scheduleRetries: false);

        allowInFlightFinish.complete();
        await Future.wait([flushFuture, secondFlush]);

        final feedAfter = await crewService.fetchFeed(group.id);
        expect(feedAfter.first.hasReacted('🔥', 'user-alex'), isFalse);
        expect(await syncService.pendingReactionCount(), 0);
      },
    );

    test(
      'outer catch exhausted attempts on listMyGroups drops dead workout and avoids zero-delay spin',
      () async {
        final group = await crewService.createGroup(
          name: 'Crew',
          displayName: 'Alex',
        );
        await syncService.cacheJoinedGroupIds([group.id]);
        final (s1, l1) = await logWorkout('Loop Test');
        await syncService.enqueueCompletedSession(
          session: s1,
          logs: l1,
          programName: 'Strength',
          streakDays: 1,
          flushImmediately: false,
        );

        crewService.onListMyGroups = () async {
          throw const PostgrestException(
            message: '500 Internal Server Error',
            code: '500',
          );
        };

        for (var i = 0; i < 3; i++) {
          await syncService.flushPending(scheduleRetries: false);
          currentNow = currentNow.add(const Duration(minutes: 10));
        }

        // 4th (= maxTerminalAttempts) failure with scheduleRetries: true drops row cleanly.
        await syncService.flushPending(scheduleRetries: true);
        final callsAt4 = crewService.listMyGroupsCalls;
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(crewService.listMyGroupsCalls, callsAt4);
        expect(await db.select(db.groupSyncOutbox).get(), isEmpty);
      },
    );

    test(
      'outer catch terminal 403 on listMyGroups drops dead workout without head-of-line blocking reactions',
      () async {
        final group = await crewService.createGroup(
          name: 'Crew',
          displayName: 'Alex',
        );
        await syncService.cacheJoinedGroupIds([group.id]);
        final (s0, l0) = await logWorkout('Existing');
        await crewService.publishActivity(
          groupId: group.id,
          displayName: 'Alex',
          payload: WorkoutActivityPayload.fromSessionLogs(
            session: s0,
            logs: l0,
            programName: 'Strength',
            streakDays: 1,
          ),
        );
        final actId = (await crewService.fetchFeed(group.id)).first.id;

        final (s1, l1) = await logWorkout('Blocked Workout');
        await syncService.enqueueCompletedSession(
          session: s1,
          logs: l1,
          programName: 'Strength',
          streakDays: 2,
          flushImmediately: false,
        );
        await syncService.enqueueReaction(
          groupId: group.id,
          activityId: actId,
          emoji: '🔥',
          desiredPresent: true,
          flushImmediately: false,
        );

        crewService.onListMyGroups = () async {
          throw const PostgrestException(message: 'Forbidden', code: '403');
        };

        final res = await syncService.flushPending(scheduleRetries: false);
        expect(res.uploadedReactions, 1);
        expect(await syncService.pendingWorkoutCount(), 0);
        expect(await syncService.pendingReactionCount(), 0);
      },
    );
  });

  group('CrewNotifier concurrency & selection regression tests', () {
    test(
      'slow selectGroup(A) completing after fast selectGroup(B) does not overwrite B feed or error state',
      () async {
        final n = CrewNotifier(
          crewService,
          syncService,
          cacheRepo,
          connectivity,
          autoLoad: false,
        );
        final gA = await n.createGroup(name: 'Group A', displayName: 'Alex');
        final gB = await n.createGroup(name: 'Group B', displayName: 'Alex');
        await n.selectGroup(gB.id);

        final slowAStarted = Completer<void>();
        final allowSlowAFinish = Completer<void>();
        crewService.onFetchFeed = (groupId) async {
          if (groupId == gA.id) {
            if (!slowAStarted.isCompleted) slowAStarted.complete();
            await allowSlowAFinish.future;
          }
          return [
            CrewActivity(
              id: 'act-$groupId',
              groupId: groupId,
              userId: 'user-alex',
              localSessionId: 1,
              displayName: 'Alex',
              programName: 'Prog',
              dayName: groupId == gA.id ? 'Workout A' : 'Workout B',
              workoutKind: CrewWorkoutKind.strength,
              durationMinutes: 30,
              totalSets: 5,
              totalVolumeKg: 1000,
              distanceMeters: 0,
              streakDays: 1,
              finishedAt: currentNow,
            ),
          ];
        };

        final fA = n.selectGroup(gA.id);
        await slowAStarted.future;
        await n.selectGroup(gB.id);
        expect(n.state.selectedGroupId, gB.id);
        expect(n.state.activities.first.dayName, 'Workout B');

        allowSlowAFinish.complete();
        await fA;

        expect(n.state.selectedGroupId, gB.id);
        expect(n.state.activities.first.dayName, 'Workout B');
        expect(n.state.isOffline, isFalse);
        n.dispose();
      },
    );

    test(
      'selectGroup(B) mid-load is not reverted when load() finishes for A',
      () async {
        final n = CrewNotifier(
          crewService,
          syncService,
          cacheRepo,
          connectivity,
          autoLoad: false,
        );
        final gA = await n.createGroup(name: 'Group A', displayName: 'Alex');
        final gB = await n.createGroup(name: 'Group B', displayName: 'Alex');
        await n.selectGroup(gA.id);

        final loadFetchStarted = Completer<void>();
        final allowLoadFetchFinish = Completer<void>();
        var firstLoadFetch = true;
        crewService.onFetchFeed = (groupId) async {
          if (groupId == gA.id && firstLoadFetch) {
            firstLoadFetch = false;
            loadFetchStarted.complete();
            await allowLoadFetchFinish.future;
          }
          return [
            CrewActivity(
              id: 'act-$groupId',
              groupId: groupId,
              userId: 'user-alex',
              localSessionId: 1,
              displayName: 'Alex',
              programName: 'Prog',
              dayName: groupId == gA.id ? 'Workout A' : 'Workout B',
              workoutKind: CrewWorkoutKind.strength,
              durationMinutes: 30,
              totalSets: 5,
              totalVolumeKg: 1000,
              distanceMeters: 0,
              streakDays: 1,
              finishedAt: currentNow,
            ),
          ];
        };

        final loadFuture = n.load(flushOutbox: false);
        await loadFetchStarted.future;

        await n.selectGroup(gB.id);
        expect(n.state.selectedGroupId, gB.id);
        expect(n.state.activities.first.dayName, 'Workout B');

        allowLoadFetchFinish.complete();
        await loadFuture;

        expect(n.state.selectedGroupId, gB.id);
        expect(n.state.activities.first.dayName, 'Workout B');
        n.dispose();
      },
    );

    test(
      'creating or joining a second group keeps the new group selected over cached first group',
      () async {
        final n = CrewNotifier(
          crewService,
          syncService,
          cacheRepo,
          connectivity,
          autoLoad: false,
        );
        final gA = await n.createGroup(name: 'Group A', displayName: 'Alex');
        expect(n.state.selectedGroupId, gA.id);

        final gB = await n.createGroup(name: 'Group B', displayName: 'Alex');
        expect(n.state.selectedGroupId, gB.id);

        // Seed a 3rd group owned by another user and join it.
        crewService.switchActiveUser('user-sam');
        final gC = await crewService.createGroup(
          name: 'Group C',
          displayName: 'Sam',
        );
        crewService.switchActiveUser('user-alex');

        await n.joinGroup(inviteCode: gC.inviteCode, displayName: 'Alex');
        expect(n.state.selectedGroupId, gC.id);
        n.dispose();
      },
    );
  });

  group('Real v4 schema migration & CrewScreen keyboard viewport regression tests', () {
    test(
      'real v4 schema from main upgrades to v6 and clearUserData wipes crew tables cleanly',
      () async {
        final prevWarn = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
        driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
        addTearDown(
          () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = prevWarn,
        );

        final dir = await Directory.systemTemp.createTemp('v4_reg_');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/fitness.sqlite');

        var initializedV4 = false;
        final upgraded = AppDatabase(
          NativeDatabase(
            file,
            setup: (raw) {
              if (initializedV4) return;
              initializedV4 = true;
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
                INSERT INTO programs (id, name, json_data) VALUES ('p1', 'Main Program', '{}');
                INSERT INTO workout_sessions (program_id, week_id, day_id, day_name) VALUES ('p1', 'w1', 'd1', 'Push');
                PRAGMA user_version = 4;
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
          upgraded.schemaVersion,
        );
        expect(
          (await upgraded.select(upgraded.programs).get()).single.name,
          'Main Program',
        );

        await upgraded
            .into(upgraded.crewCache)
            .insert(
              CrewCacheCompanion.insert(cacheKey: 'groups', jsonData: '[]'),
            );
        await upgraded
            .into(upgraded.crewReactionOutbox)
            .insert(
              CrewReactionOutboxCompanion.insert(
                groupId: 'g1',
                activityId: 'a1',
                emoji: '🔥',
                desiredPresent: true,
              ),
            );
        await upgraded
            .into(upgraded.groupSyncOutbox)
            .insert(
              GroupSyncOutboxCompanion.insert(
                localSessionId: 1,
                payloadJson: '{}',
                nextRetryAt: Value(DateTime(2026, 11, 2)),
              ),
            );

        await upgraded.clearUserData();
        expect(await upgraded.select(upgraded.programs).get(), hasLength(1));
        expect(await upgraded.select(upgraded.workoutSessions).get(), isEmpty);
        expect(await upgraded.select(upgraded.groupSyncOutbox).get(), isEmpty);
        expect(
          await upgraded.select(upgraded.crewReactionOutbox).get(),
          isEmpty,
        );
        expect(await upgraded.select(upgraded.crewCache).get(), isEmpty);
      },
    );

    testWidgets(
      'CrewScreen create & join bottom sheets do not overflow on 320x480 viewport with open keyboard',
      (tester) async {
        tester.view.physicalSize = const Size(320, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.view.resetViewInsets();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              crewServiceProvider.overrideWithValue(crewService),
              crewCacheRepositoryProvider.overrideWithValue(cacheRepo),
              connectivityMonitorProvider.overrideWithValue(connectivity),
              crewSyncServiceProvider.overrideWithValue(syncService),
            ],
            child: const MaterialApp(home: CrewScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.drag(find.byType(ListView), const Offset(0, -250));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Create a group'));
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();
        expect(find.text('Create & copy code'), findsOneWidget);
        expect(tester.takeException(), isNull);

        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.text('Create & copy code'))).pop();
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Join with invite code'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Join with invite code'));
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();
        expect(find.text('Join group'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
