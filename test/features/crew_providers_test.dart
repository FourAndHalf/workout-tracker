import 'package:drift/native.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/crew_model.dart';
import 'package:fitness_tracker/data/repositories/crew_cache_repository.dart';
import 'package:fitness_tracker/data/repositories/workout_repository.dart';
import 'package:fitness_tracker/features/crew/crew_providers.dart';
import 'package:fitness_tracker/services/connectivity_monitor.dart';
import 'package:fitness_tracker/services/crew_service.dart';
import 'package:fitness_tracker/services/crew_sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _ThrowingCrewService extends InMemoryCrewService {
  Object? errorToThrow;

  _ThrowingCrewService({super.initialUserId});

  @override
  Future<String> ensureSignedIn() async {
    if (errorToThrow != null) throw errorToThrow!;
    return super.ensureSignedIn();
  }
}

void main() {
  late AppDatabase db;
  late WorkoutRepository workoutRepo;
  late InMemoryCrewService crewService;
  late CrewCacheRepository cacheRepo;
  late FakeConnectivityMonitor connectivity;
  late CrewSyncService syncService;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    workoutRepo = WorkoutRepository(db);
    crewService = InMemoryCrewService(initialUserId: 'user-alex');
    cacheRepo = CrewCacheRepository(db);
    connectivity = FakeConnectivityMonitor(initialOnline: true);
    syncService = CrewSyncService(
      db: db,
      crewService: crewService,
      cacheRepo: cacheRepo,
      connectivityMonitor: connectivity,
    );
  });

  tearDown(() async {
    syncService.dispose();
    connectivity.dispose();
    await db.close();
  });

  CrewNotifier createNotifier({bool autoLoad = false}) => CrewNotifier(
    crewService,
    syncService,
    cacheRepo,
    connectivity,
    autoLoad: autoLoad,
  );

  Future<void> seedWorkoutActivity(String groupId, String dayName) async {
    final sessionId = await workoutRepo.startSession(
      programId: 'split-gym-ul-4',
      weekId: 'w1',
      dayId: 'd1',
      dayName: dayName,
    );
    await workoutRepo.logExerciseSet(
      sessionId: sessionId,
      blockId: 'b1',
      exerciseId: 'bench',
      exerciseName: 'Bench Press',
      blockType: 'straight',
      logMode: 'weightReps',
      setNumber: 1,
      weight: 80,
      reps: 8,
    );
    await workoutRepo.finishSession(sessionId);
    final session = (await workoutRepo.getCompletedSessions()).firstWhere(
      (s) => s.id == sessionId,
    );
    final logs = await workoutRepo.getLogsForSession(sessionId);
    await crewService.publishActivity(
      groupId: groupId,
      displayName: 'Alex',
      payload: WorkoutActivityPayload.fromSessionLogs(
        session: session,
        logs: logs,
        programName: 'Gym Upper / Lower',
        streakDays: 2,
      ),
    );
  }

  test('cache-first offline load survives cold restart without network', () async {
    final notifier1 = createNotifier();
    final group = await notifier1.createGroup(
      name: 'Morning Crew',
      displayName: 'Alex',
    );
    await seedWorkoutActivity(group.id, 'Upper A');
    await notifier1.load();
    expect(notifier1.state.activities, hasLength(1));
    notifier1.dispose();

    // Go offline and simulate cold app restart with fresh CrewNotifier.
    connectivity.setOnline(false);
    crewService.isOffline = true;

    final notifier2 = createNotifier();
    await notifier2.load();

    expect(notifier2.state.isLoading, isFalse);
    expect(notifier2.state.isOffline, isTrue);
    expect(notifier2.state.isShowingCachedData, isTrue);
    expect(notifier2.state.currentUserId, 'user-alex');
    expect(notifier2.state.groups.map((g) => g.id), [group.id]);
    expect(notifier2.state.members, hasLength(1));
    expect(notifier2.state.activities, hasLength(1));
    expect(notifier2.state.activities.first.dayName, 'Upper A');
    notifier2.dispose();
  });

  test('offline group switching loads cached members and feed', () async {
    final notifier = createNotifier();
    final groupA = await notifier.createGroup(name: 'Crew A', displayName: 'Alex');
    await seedWorkoutActivity(groupA.id, 'Push Day');

    final groupB = await notifier.createGroup(name: 'Crew B', displayName: 'Alex');
    await seedWorkoutActivity(groupB.id, 'Run 5K');

    // Load both groups while online so both are cached locally.
    await notifier.selectGroup(groupA.id);
    await notifier.selectGroup(groupB.id);
    expect(notifier.state.selectedGroupId, groupB.id);
    expect(notifier.state.activities.first.dayName, 'Run 5K');

    // Switch back to groupA while completely offline.
    connectivity.setOnline(false);
    crewService.isOffline = true;
    await notifier.selectGroup(groupA.id);

    expect(notifier.state.selectedGroupId, groupA.id);
    expect(notifier.state.isOffline, isTrue);
    expect(notifier.state.isShowingCachedData, isTrue);
    expect(notifier.state.activities, hasLength(1));
    expect(notifier.state.activities.first.dayName, 'Push Day');
    notifier.dispose();
  });

  test('offline reaction queueing persists overlay across reload and auto-syncs on reconnect', () async {
    final notifier1 = createNotifier();
    final group = await notifier1.createGroup(name: 'Gym Crew', displayName: 'Alex');
    await seedWorkoutActivity(group.id, 'Leg Day');
    await notifier1.load();
    final activityId = notifier1.state.activities.first.id;
    notifier1.dispose();

    // Go offline and react in a new notifier instance.
    connectivity.setOnline(false);
    crewService.isOffline = true;

    final notifier2 = createNotifier();
    await notifier2.load();
    await notifier2.toggleReaction(activityId, '🔥');

    expect(notifier2.state.activities.first.hasReacted('🔥', 'user-alex'), isTrue);
    expect(notifier2.state.pendingReactionCount, 1);
    expect(notifier2.state.pendingSyncCount, 1);
    expect(
      notifier2.state.pendingReactionKeys,
      {crewReactionKey(activityId, '🔥')},
    );
    notifier2.dispose();

    // Simulate cold restart still offline: queued reaction remains visible & marked pending.
    final notifier3 = createNotifier();
    await notifier3.load();
    expect(notifier3.state.activities.first.hasReacted('🔥', 'user-alex'), isTrue);
    expect(notifier3.state.pendingReactionCount, 1);
    expect(
      notifier3.state.pendingReactionKeys,
      {crewReactionKey(activityId, '🔥')},
    );

    // Restore connectivity at any time -> auto-sync flushes & clears pending indicator.
    crewService.isOffline = false;
    connectivity.setOnline(true);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(notifier3.state.isOffline, isFalse);
    expect(notifier3.state.isShowingCachedData, isFalse);
    expect(notifier3.state.pendingReactionCount, 0);
    expect(notifier3.state.pendingSyncCount, 0);
    expect(notifier3.state.pendingReactionKeys, isEmpty);
    expect((await crewService.fetchFeed(group.id)).first.reactionCount('🔥'), 1);
    notifier3.dispose();
  });

  test('offline group mutations fail with CrewOfflineException without corrupting cache', () async {
    final notifier = createNotifier();
    final group = await notifier.createGroup(name: 'Steady Crew', displayName: 'Alex');
    await seedWorkoutActivity(group.id, 'Pull Day');
    await notifier.load();
    final initialCode = notifier.state.selectedGroup!.inviteCode;

    connectivity.setOnline(false);
    crewService.isOffline = true;
    await notifier.load();

    await expectLater(
      notifier.createGroup(name: 'New Crew', displayName: 'Alex'),
      throwsA(isA<CrewOfflineException>()),
    );
    await expectLater(
      notifier.joinGroup(inviteCode: 'ABC123', displayName: 'Alex'),
      throwsA(isA<CrewOfflineException>()),
    );
    await expectLater(
      notifier.leaveSelectedGroup(),
      throwsA(isA<CrewOfflineException>()),
    );
    await expectLater(
      notifier.rotateInviteCode(),
      throwsA(isA<CrewOfflineException>()),
    );
    await expectLater(
      notifier.updateDisplayName('Alex Updated'),
      throwsA(isA<CrewOfflineException>()),
    );
    await expectLater(
      notifier.deleteAllCloudData(),
      throwsA(isA<CrewOfflineException>()),
    );

    // Cached state must remain completely intact.
    expect(notifier.state.groups.map((g) => g.id), [group.id]);
    expect(notifier.state.selectedGroupId, group.id);
    expect(notifier.state.selectedGroup!.inviteCode, initialCode);
    expect(notifier.state.activities, hasLength(1));
    expect((await cacheRepo.getGroups()).map((g) => g.id), [group.id]);
    notifier.dispose();
  });

  test('online non-offline auth/server errors do not mark CrewState as offline', () async {
    final throwingService = _ThrowingCrewService(initialUserId: 'user-alex')
      ..errorToThrow = const AuthException('Anonymous sign-ins are disabled');
    final localSync = CrewSyncService(
      db: db,
      crewService: throwingService,
      cacheRepo: cacheRepo,
      connectivityMonitor: connectivity,
    );
    addTearDown(localSync.dispose);

    final notifier = CrewNotifier(
      throwingService,
      localSync,
      cacheRepo,
      connectivity,
      autoLoad: false,
    );
    addTearDown(notifier.dispose);

    await notifier.load();
    expect(notifier.state.isLoading, isFalse);
    expect(notifier.state.isOffline, isFalse);
    expect(
      notifier.state.errorMessage,
      "Couldn't verify your session right now. Please try again.",
    );

    // HTTP 5xx AuthRetryableFetchException with statusCode is a server error, not offline.
    expect(
      isOfflineCrewError(
        AuthRetryableFetchException(message: 'Internal error', statusCode: '500'),
      ),
      isFalse,
    );
    // Transport-level AuthRetryableFetchException without statusCode is offline.
    expect(
      isOfflineCrewError(
        AuthRetryableFetchException(message: 'Connection failed'),
      ),
      isTrue,
    );
  });
}
