import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/crew_model.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutSession _session({
  int id = 1,
  String dayName = 'Upper A',
  DateTime? startedAt,
  DateTime? finishedAt,
}) {
  final start = startedAt ?? DateTime(2026, 10, 20, 8, 0);
  return WorkoutSession(
    id: id,
    programId: 'split-gym-ul-4',
    weekId: 'w1',
    dayId: 'd1',
    dayName: dayName,
    startedAt: start,
    finishedAt: finishedAt ?? start.add(const Duration(minutes: 45)),
    notes: null,
  );
}

ExerciseLog _log({
  required int id,
  required String name,
  String logMode = 'weightReps',
  double? weight,
  int? reps,
  double? distanceMeters,
}) => ExerciseLog(
  id: id,
  sessionId: 1,
  blockId: 'b1',
  exerciseId: 'e$id',
  exerciseName: name,
  blockType: 'straight',
  logMode: logMode,
  setNumber: 1,
  weight: weight,
  reps: reps,
  targetReps: reps,
  hitFailure: false,
  durationSeconds: null,
  distanceMeters: distanceMeters,
  notes: null,
  loggedAt: DateTime(2026, 10, 20, 8, 10),
);

void main() {
  test('invite code normalization and formatting', () {
    expect(normalizeInviteCode(' k7m-4qp '), 'K7M4QP');
    expect(formatInviteCode('k7m4qp'), 'K7M-4QP');
    expect(formatInviteCode('AB12'), 'AB12');
  });

  test('WorkoutActivityPayload summarizes strength workouts accurately', () {
    final payload = WorkoutActivityPayload.fromSessionLogs(
      session: _session(dayName: 'Upper A'),
      logs: [
        _log(id: 1, name: 'Barbell Bench Press', weight: 80, reps: 8),
        _log(id: 2, name: 'Barbell Squat', weight: 100, reps: 5),
      ],
      programName: 'Gym Upper / Lower',
      streakDays: 4,
    );

    expect(payload.workoutKind, CrewWorkoutKind.strength);
    expect(payload.durationMinutes, 45);
    expect(payload.totalSets, 2);
    expect(payload.totalVolumeKg, 80 * 8 + 100 * 5);
    expect(payload.topLiftSummary, 'Barbell Squat · 100 kg');
    expect(payload.streakDays, 4);
  });

  test('WorkoutActivityPayload summarizes endurance runs accurately', () {
    final payload = WorkoutActivityPayload.fromSessionLogs(
      session: _session(dayName: 'Tempo 5K'),
      logs: [
        _log(
          id: 1,
          name: 'Tempo Run',
          logMode: 'distance',
          distanceMeters: 5000,
        ),
      ],
      programName: 'Endurance Running',
      streakDays: 2,
    );

    expect(payload.workoutKind, CrewWorkoutKind.endurance);
    expect(payload.distanceMeters, 5000);
    expect(payload.topLiftSummary, isNull);
  });

  test('computeWeeklyStandings counts weekdays trained and sorts desc', () {
    final now = DateTime(2026, 10, 22, 18); // Thursday
    final members = [
      CrewMember(
        groupId: 'g1',
        userId: 'u1',
        displayName: 'Alex',
        role: 'owner',
        joinedAt: DateTime(2026, 10, 1),
      ),
      CrewMember(
        groupId: 'g1',
        userId: 'u2',
        displayName: 'Sam',
        role: 'member',
        joinedAt: DateTime(2026, 10, 2),
      ),
    ];
    final activities = [
      CrewActivity(
        id: 'a1',
        groupId: 'g1',
        userId: 'u2',
        localSessionId: 1,
        displayName: 'Sam',
        programName: 'Endurance Running',
        dayName: '5K Easy',
        workoutKind: CrewWorkoutKind.endurance,
        durationMinutes: 30,
        totalSets: 1,
        totalVolumeKg: 0,
        distanceMeters: 5000,
        streakDays: 3,
        finishedAt: DateTime(2026, 10, 19, 7), // Mon
      ),
      CrewActivity(
        id: 'a2',
        groupId: 'g1',
        userId: 'u2',
        localSessionId: 2,
        displayName: 'Sam',
        programName: 'Badminton Conditioning',
        dayName: 'Footwork',
        workoutKind: CrewWorkoutKind.mobility,
        durationMinutes: 35,
        totalSets: 6,
        totalVolumeKg: 0,
        distanceMeters: 0,
        streakDays: 4,
        finishedAt: DateTime(2026, 10, 21, 7), // Wed
      ),
      CrewActivity(
        id: 'a3',
        groupId: 'g1',
        userId: 'u1',
        localSessionId: 1,
        displayName: 'Alex',
        programName: 'Gym Upper / Lower',
        dayName: 'Upper A',
        workoutKind: CrewWorkoutKind.strength,
        durationMinutes: 50,
        totalSets: 12,
        totalVolumeKg: 4200,
        distanceMeters: 0,
        streakDays: 1,
        finishedAt: DateTime(2026, 10, 20, 9), // Tue
      ),
    ];

    final standings = computeWeeklyStandings(
      members: members,
      activities: activities,
      now: now,
    );

    expect(standings.first.member.displayName, 'Sam');
    expect(standings.first.trainedWeekdays, {1, 3});
    expect(standings.first.latestStreak, 4);
    expect(standings.last.member.displayName, 'Alex');
    expect(standings.last.trainedWeekdays, {2});
  });

  test('CrewGroup toJson/fromJson round-trip preserves wire keys', () {
    final created = DateTime.utc(2026, 10, 1, 12, 30);
    final group = CrewGroup(
      id: 'g-1',
      name: 'Morning Lifters',
      inviteCode: 'K7M4QP',
      ownerId: 'u-1',
      maxMembers: 8,
      createdAt: created,
    );

    final json = group.toJson();
    expect(json['invite_code'], 'K7M4QP');
    expect(json['owner_id'], 'u-1');
    expect(json['max_members'], 8);

    final decoded = CrewGroup.fromJson(json);
    expect(decoded.id, group.id);
    expect(decoded.name, group.name);
    expect(decoded.inviteCode, group.inviteCode);
    expect(decoded.formattedCode, 'K7M-4QP');
    expect(decoded.ownerId, group.ownerId);
    expect(decoded.maxMembers, 8);
    expect(decoded.createdAt, created);
  });

  test('CrewMember toJson/fromJson round-trip and initials', () {
    final joined = DateTime.utc(2026, 10, 2, 9, 15);
    final member = CrewMember(
      groupId: 'g-1',
      userId: 'u-2',
      displayName: 'Sam Rivera',
      role: 'member',
      joinedAt: joined,
    );

    final json = member.toJson();
    expect(json['group_id'], 'g-1');
    expect(json['user_id'], 'u-2');
    expect(json['display_name'], 'Sam Rivera');

    final decoded = CrewMember.fromJson(json);
    expect(decoded.groupId, member.groupId);
    expect(decoded.userId, member.userId);
    expect(decoded.displayName, 'Sam Rivera');
    expect(decoded.role, 'member');
    expect(decoded.isOwner, isFalse);
    expect(decoded.initials, 'SR');
    expect(decoded.joinedAt, joined);
  });

  test('CrewReaction toJson/fromJson round-trip', () {
    const reaction = CrewReaction(
      activityId: 'act-9',
      userId: 'u-3',
      emoji: '🔥',
    );
    final json = reaction.toJson();
    expect(json, {
      'activity_id': 'act-9',
      'user_id': 'u-3',
      'emoji': '🔥',
    });

    final decoded = CrewReaction.fromJson(json);
    expect(decoded.activityId, 'act-9');
    expect(decoded.userId, 'u-3');
    expect(decoded.emoji, '🔥');
  });

  test('CrewActivity toJson/fromJson round-trip preserves reactions and metrics', () {
    final finishedAt = DateTime.utc(2026, 10, 20, 7, 45);
    final activity = CrewActivity(
      id: 'act-1',
      groupId: 'g-1',
      userId: 'u-1',
      localSessionId: 42,
      displayName: 'Alex',
      programName: 'Gym Upper / Lower',
      dayName: 'Upper A',
      workoutKind: CrewWorkoutKind.strength,
      durationMinutes: 52,
      totalSets: 16,
      totalVolumeKg: 4850.5,
      distanceMeters: 0,
      topLiftSummary: 'Bench Press · 90 kg',
      streakDays: 5,
      finishedAt: finishedAt,
      reactions: const [
        CrewReaction(activityId: 'act-1', userId: 'u-2', emoji: '🔥'),
        CrewReaction(activityId: 'act-1', userId: 'u-3', emoji: '🔥'),
        CrewReaction(activityId: 'act-1', userId: 'u-2', emoji: '💪'),
      ],
    );

    final json = activity.toJson();
    expect(json['local_session_id'], 42);
    expect(json['workout_kind'], 'strength');
    expect(json['reactions'], hasLength(3));

    final decoded = CrewActivity.fromJson(json);
    expect(decoded.id, activity.id);
    expect(decoded.groupId, activity.groupId);
    expect(decoded.userId, activity.userId);
    expect(decoded.localSessionId, 42);
    expect(decoded.displayName, 'Alex');
    expect(decoded.programName, 'Gym Upper / Lower');
    expect(decoded.dayName, 'Upper A');
    expect(decoded.workoutKind, CrewWorkoutKind.strength);
    expect(decoded.durationMinutes, 52);
    expect(decoded.totalSets, 16);
    expect(decoded.totalVolumeKg, 4850.5);
    expect(decoded.distanceMeters, 0);
    expect(decoded.topLiftSummary, 'Bench Press · 90 kg');
    expect(decoded.streakDays, 5);
    expect(decoded.finishedAt, finishedAt);
    expect(decoded.reactions, hasLength(3));
    expect(decoded.reactionCount('🔥'), 2);
    expect(decoded.reactionCount('💪'), 1);
    expect(decoded.hasReacted('🔥', 'u-2'), isTrue);
    expect(decoded.hasReacted('🔥', 'u-1'), isFalse);
    expect(decoded.hasReacted('🔥', null), isFalse);
  });

  test('PendingCrewReaction and crewReactionKey build stable keys', () {
    expect(crewReactionKey('act-1', '🔥'), 'act-1::🔥');

    const pending = PendingCrewReaction(
      groupId: 'g-1',
      activityId: 'act-1',
      emoji: '👏',
      desiredPresent: true,
      attempts: 2,
      lastError: 'timeout',
    );
    expect(pending.key, 'act-1::👏');
    expect(pending.desiredPresent, isTrue);
    expect(pending.attempts, 2);
    expect(pending.lastError, 'timeout');
  });
}
