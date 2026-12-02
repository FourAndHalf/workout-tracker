import 'dart:async';

import 'package:drift/native.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/crew_model.dart';
import 'package:fitness_tracker/data/repositories/crew_cache_repository.dart';
import 'package:fitness_tracker/data/repositories/workout_repository.dart';
import 'package:fitness_tracker/services/connectivity_monitor.dart';
import 'package:fitness_tracker/services/crew_service.dart';
import 'package:fitness_tracker/services/crew_sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _ScriptedCrewService extends InMemoryCrewService {
  Future<void> Function(String groupId, WorkoutActivityPayload payload)?
  onPublish;
  Future<void> Function(String activityId, String emoji, bool present)?
  onSetReaction;
  int publishCalls = 0;
  int setReactionCalls = 0;

  _ScriptedCrewService({super.initialUserId});

  @override
  Future<void> publishActivity({
    required String groupId,
    required String displayName,
    required WorkoutActivityPayload payload,
  }) async {
    publishCalls++;
    if (onPublish != null) {
      await onPublish!(groupId, payload);
    }
    await super.publishActivity(
      groupId: groupId,
      displayName: displayName,
      payload: payload,
    );
  }

  @override
  Future<void> setReaction({
    required String activityId,
    required String emoji,
    required bool present,
  }) async {
    setReactionCalls++;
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
        maxDelay: Duration(seconds: 40),
        maxTerminalAttempts: 5,
      ),
    );
  });

  tearDown(() async {
    syncService.dispose();
    connectivity.dispose();
    await db.close();
  });

  Future<(WorkoutSession, List<ExerciseLog>)> logFinishedSession(
    String dayName,
  ) async {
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
      exerciseName: 'Barbell Squat',
      blockType: 'straight',
      logMode: 'weightReps',
      setNumber: 1,
      weight: 100,
      reps: 5,
    );
    await workoutRepo.finishSession(sessionId);
    final sessions = await workoutRepo.getCompletedSessions();
    final session = sessions.firstWhere((s) => s.id == sessionId);
    final logs = await workoutRepo.getLogsForSession(sessionId);
    return (session, logs);
  }

  test('queues offline workouts and flushes to all joined groups on reconnect', () async {
    await syncService.saveDisplayName('Alex');
    final groupA = await crewService.createGroup(
      name: 'Gym Crew',
      displayName: 'Alex',
    );
    final groupB = await crewService.createGroup(
      name: 'Badminton Crew',
      displayName: 'Alex',
    );
    await syncService.cacheJoinedGroupIds([groupA.id, groupB.id]);

    // Go offline and finish a workout.
    crewService.isOffline = true;
    final (session, logs) = await logFinishedSession('Lower A');
    await syncService.enqueueCompletedSession(
      session: session,
      logs: logs,
      programName: 'Gym Upper / Lower',
      streakDays: 3,
    );

    // Local outbox holds the workout safely while offline.
    expect(await syncService.pendingCount(), 1);

    // Come back online and flush.
    crewService.isOffline = false;
    final result = await syncService.flushPending();
    expect(result.uploadedCount, 1);
    expect(result.remainingCount, 0);
    expect(await syncService.pendingCount(), 0);

    // Published to BOTH joined groups.
    final feedA = await crewService.fetchFeed(groupA.id);
    final feedB = await crewService.fetchFeed(groupB.id);
    expect(feedA, hasLength(1));
    expect(feedB, hasLength(1));
    expect(feedA.first.dayName, 'Lower A');
    expect(feedA.first.topLiftSummary, 'Barbell Squat · 100 kg');
  });

  test('solo users with no joined groups do not accumulate outbox rows', () async {
    final (session, logs) = await logFinishedSession('Solo Push');
    await syncService.enqueueCompletedSession(
      session: session,
      logs: logs,
      programName: 'Strength & Hypertrophy',
      streakDays: 1,
    );

    expect(await syncService.pendingCount(), 0);
  });

  test('coalesces reaction toggles per (activityId, emoji) and overlays cached feed', () async {
    final group = await crewService.createGroup(
      name: 'Gym Crew',
      displayName: 'Alex',
    );
    final (session, logs) = await logFinishedSession('Upper A');
    await crewService.publishActivity(
      groupId: group.id,
      displayName: 'Alex',
      payload: WorkoutActivityPayload.fromSessionLogs(
        session: session,
        logs: logs,
        programName: 'Gym Upper / Lower',
        streakDays: 1,
      ),
    );
    final feed = await crewService.fetchFeed(group.id);
    await cacheRepo.saveFeed(group.id, feed);
    final activityId = feed.first.id;

    // Go offline and toggle the same (activityId, emoji) multiple times.
    connectivity.setOnline(false);
    await syncService.enqueueReaction(
      groupId: group.id,
      activityId: activityId,
      emoji: '🔥',
      desiredPresent: true,
    );
    await syncService.enqueueReaction(
      groupId: group.id,
      activityId: activityId,
      emoji: '🔥',
      desiredPresent: false,
    );
    await syncService.enqueueReaction(
      groupId: group.id,
      activityId: activityId,
      emoji: '🔥',
      desiredPresent: true,
    );

    expect(await syncService.pendingReactionCount(), 1);
    expect(await syncService.pendingReactionKeys(), {crewReactionKey(activityId, '🔥')});

    final cachedFeed = (await cacheRepo.getFeed(group.id)).activities;
    expect(cachedFeed.first.hasReacted('🔥', 'user-alex'), isTrue);

    // Flushing while offline does not increment attempts or clear the outbox.
    final offlineResult = await syncService.flushPending();
    expect(offlineResult.uploadedCount, 0);
    expect(offlineResult.remainingReactions, 1);
    final pendingRows = await syncService.getPendingReactions();
    expect(pendingRows.single.attempts, 0);
    expect(pendingRows.single.nextRetryAt, isNull);

    // Come back online and flush idempotently.
    connectivity.setOnline(true);
    final onlineResult = await syncService.flushPending(ignoreBackoff: true);
    expect(onlineResult.uploadedReactions, 1);
    expect(onlineResult.remainingCount, 0);
    expect((await crewService.fetchFeed(group.id)).first.reactionCount('🔥'), 1);
  });

  test('setReaction retries are idempotent and do not duplicate server reactions', () async {
    final group = await crewService.createGroup(
      name: 'Gym Crew',
      displayName: 'Alex',
    );
    final (session, logs) = await logFinishedSession('Push');
    await crewService.publishActivity(
      groupId: group.id,
      displayName: 'Alex',
      payload: WorkoutActivityPayload.fromSessionLogs(
        session: session,
        logs: logs,
        programName: 'Strength',
        streakDays: 1,
      ),
    );
    final activityId = (await crewService.fetchFeed(group.id)).first.id;

    await crewService.setReaction(activityId: activityId, emoji: '💪', present: true);
    await crewService.setReaction(activityId: activityId, emoji: '💪', present: true);
    expect((await crewService.fetchFeed(group.id)).first.reactionCount('💪'), 1);

    await crewService.setReaction(activityId: activityId, emoji: '💪', present: false);
    await crewService.setReaction(activityId: activityId, emoji: '💪', present: false);
    expect((await crewService.fetchFeed(group.id)).first.reactionCount('💪'), 0);
  });

  test('applies exponential retry backoff with injected clock and honors ignoreBackoff', () async {
    const policy = RetryBackoffPolicy(
      initialDelay: Duration(seconds: 5),
      maxDelay: Duration(seconds: 40),
    );
    expect(policy.delayForAttempt(1), const Duration(seconds: 5));
    expect(policy.delayForAttempt(2), const Duration(seconds: 10));
    expect(policy.delayForAttempt(3), const Duration(seconds: 20));
    expect(policy.delayForAttempt(4), const Duration(seconds: 40));
    expect(policy.delayForAttempt(5), const Duration(seconds: 40));

    final group = await crewService.createGroup(name: 'Gym Crew', displayName: 'Alex');
    await syncService.cacheJoinedGroupIds([group.id]);
    await cacheRepo.saveGroups([group]);

    final (session, logs) = await logFinishedSession('Pull');
    await syncService.enqueueCompletedSession(
      session: session,
      logs: logs,
      programName: 'Strength',
      streakDays: 2,
      flushImmediately: false,
    );

    crewService.onPublish = (_, _) async => throw TimeoutException('slow network');

    // Attempt 1 fails -> backoff 5s.
    final r1 = await syncService.flushPending(scheduleRetries: false);
    expect(r1.uploadedWorkouts, 0);
    expect(r1.remainingWorkouts, 1);
    var rows = await db.select(db.groupSyncOutbox).get();
    expect(rows.single.attempts, 1);
    expect(rows.single.nextRetryAt, currentNow.add(const Duration(seconds: 5)));

    // Before 5s elapsed, flushPending() skips due to backoff.
    final callsBeforeBackoff = crewService.publishCalls;
    currentNow = currentNow.add(const Duration(seconds: 4));
    await syncService.flushPending(scheduleRetries: false);
    expect(crewService.publishCalls, callsBeforeBackoff);

    // At 5s elapsed, attempt 2 runs and fails -> backoff 10s.
    currentNow = currentNow.add(const Duration(seconds: 1));
    await syncService.flushPending(scheduleRetries: false);
    rows = await db.select(db.groupSyncOutbox).get();
    expect(rows.single.attempts, 2);
    expect(rows.single.nextRetryAt, currentNow.add(const Duration(seconds: 10)));

    // Reconnect / ignoreBackoff: true bypasses future nextRetryAt and succeeds.
    crewService.onPublish = null;
    final r3 = await syncService.flushPending(ignoreBackoff: true, scheduleRetries: false);
    expect(r3.uploadedWorkouts, 1);
    expect(r3.remainingWorkouts, 0);
  });

  test('terminal errors drop dead rows without head-of-line blocking subsequent items', () async {
    final group = await crewService.createGroup(name: 'Gym Crew', displayName: 'Alex');
    final (s1, l1) = await logFinishedSession('Dead Activity');
    await crewService.publishActivity(
      groupId: group.id,
      displayName: 'Alex',
      payload: WorkoutActivityPayload.fromSessionLogs(
        session: s1,
        logs: l1,
        programName: 'Strength',
        streakDays: 1,
      ),
    );
    final validActivityId = (await crewService.fetchFeed(group.id)).first.id;

    // Enqueue a reaction for a deleted activity (terminal FK 23503) before a valid reaction.
    await syncService.enqueueReaction(
      groupId: group.id,
      activityId: 'deleted-activity',
      emoji: '🔥',
      desiredPresent: true,
      flushImmediately: false,
    );
    currentNow = currentNow.add(const Duration(seconds: 1));
    await syncService.enqueueReaction(
      groupId: group.id,
      activityId: validActivityId,
      emoji: '👏',
      desiredPresent: true,
      flushImmediately: false,
    );

    crewService.onSetReaction = (activityId, emoji, present) async {
      if (activityId == 'deleted-activity') {
        throw const PostgrestException(
          message: 'insert or update on table violates foreign key constraint',
          code: '23503',
        );
      }
    };

    final res = await syncService.flushPending(scheduleRetries: false);
    expect(res.uploadedReactions, 1);
    expect(res.remainingReactions, 0);
    expect((await crewService.fetchFeed(group.id)).first.reactionCount('👏'), 1);
  });

  test('single-flight coalesced flushing runs a second pass for mid-flight enqueues', () async {
    final group = await crewService.createGroup(name: 'Gym Crew', displayName: 'Alex');
    await syncService.cacheJoinedGroupIds([group.id]);
    await cacheRepo.saveGroups([group]);

    final (s1, l1) = await logFinishedSession('Session 1');
    final (s2, l2) = await logFinishedSession('Session 2');
    await syncService.enqueueCompletedSession(
      session: s1,
      logs: l1,
      programName: 'Strength',
      streakDays: 1,
      flushImmediately: false,
    );

    final firstUploadStarted = Completer<void>();
    final allowFirstUploadFinish = Completer<void>();
    var firstPass = true;
    crewService.onPublish = (_, _) async {
      if (firstPass) {
        firstPass = false;
        firstUploadStarted.complete();
        await allowFirstUploadFinish.future;
      }
    };

    final f1 = syncService.flushPending(scheduleRetries: false);
    await firstUploadStarted.future;

    // Enqueue a second workout while the first flush is in flight.
    await syncService.enqueueCompletedSession(
      session: s2,
      logs: l2,
      programName: 'Strength',
      streakDays: 2,
      flushImmediately: false,
    );
    final f2 = syncService.flushPending(scheduleRetries: false);

    allowFirstUploadFinish.complete();
    final results = await Future.wait([f1, f2]);
    expect(results[0].uploadedWorkouts, 2);
    expect(results[0].remainingWorkouts, 0);
    expect(results[1].uploadedWorkouts, 2);
    expect(crewService.publishCalls, 2);
    expect((await crewService.fetchFeed(group.id)), hasLength(2));
  });

  test('statusStream emits updates and dispose cancels scheduled retry timers', () async {
    final group = await crewService.createGroup(name: 'Gym Crew', displayName: 'Alex');
    await syncService.cacheJoinedGroupIds([group.id]);

    final statuses = <CrewSyncStatus>[];
    final sub = syncService.statusStream.listen(statuses.add);
    addTearDown(sub.cancel);

    crewService.onPublish = (_, _) async => throw TimeoutException('transient');

    final (session, logs) = await logFinishedSession('Timer Test');
    await syncService.enqueueCompletedSession(
      session: session,
      logs: logs,
      programName: 'Strength',
      streakDays: 1,
    );

    // Dispose immediately after transient error schedules retry timer.
    syncService.dispose();
    await Future<void>.delayed(Duration.zero);

    expect(statuses, isNotEmpty);
    expect(statuses.any((s) => s.pendingWorkouts == 1), isTrue);
    expect(await syncService.pendingCount(), 0); // disposed returns 0 safely
  });
}
