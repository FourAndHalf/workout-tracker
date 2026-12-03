/// Models and pure analytics helpers for Async Friends Groups (Training Crew).
library;

import 'dart:math' as math;

import '../database/app_database.dart';
import 'milestone_token.dart';

List<int> _parseMilestones(dynamic raw) {
  if (raw is! List) return const [];
  final result = <int>{};
  for (final item in raw) {
    if (item is num) {
      final value = item.toInt();
      if (isWorkoutMilestone(value)) result.add(value);
    }
  }
  return result.toList()..sort();
}

int? _parseUnlockedMilestone(dynamic raw) {
  if (raw is! num) return null;
  final value = raw.toInt();
  return isWorkoutMilestone(value) ? value : null;
}

List<int> _sanitizeMilestones(Iterable<int> values) {
  final result = <int>{
    for (final v in values)
      if (isWorkoutMilestone(v)) v,
  };
  return result.toList()..sort();
}

/// Broad workout category so friends running completely different routines
/// (lifting, running, mobility, sport conditioning) render cleanly in one feed.
enum CrewWorkoutKind {
  strength('strength'),
  endurance('endurance'),
  mobility('mobility'),
  general('general');

  final String wireValue;
  const CrewWorkoutKind(this.wireValue);

  static CrewWorkoutKind fromWire(String? value) {
    for (final kind in values) {
      if (kind.wireValue == value) return kind;
    }
    return CrewWorkoutKind.general;
  }
}

/// Strips non-alphanumeric characters and uppercases a user-entered code.
String normalizeInviteCode(String raw) =>
    raw.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Formats a 6-character code as `K7M-4QP` for scannability.
String formatInviteCode(String code) {
  final normalized = normalizeInviteCode(code);
  if (normalized.length != 6) return normalized;
  return '${normalized.substring(0, 3)}-${normalized.substring(3)}';
}

/// Stable key for pending reaction tracking (`'$activityId::$emoji'`).
String crewReactionKey(String activityId, String emoji) =>
    '$activityId::$emoji';

class PendingCrewReaction {
  final String groupId;
  final String activityId;
  final String emoji;
  final bool desiredPresent;
  final int attempts;
  final String? lastError;

  const PendingCrewReaction({
    required this.groupId,
    required this.activityId,
    required this.emoji,
    required this.desiredPresent,
    this.attempts = 0,
    this.lastError,
  });

  String get key => crewReactionKey(activityId, emoji);
}

class CrewGroup {
  final String id;
  final String name;
  final String inviteCode;
  final String ownerId;
  final int maxMembers;
  final DateTime createdAt;

  const CrewGroup({
    required this.id,
    required this.name,
    required this.inviteCode,
    required this.ownerId,
    this.maxMembers = 20,
    required this.createdAt,
  });

  String get formattedCode => formatInviteCode(inviteCode);

  factory CrewGroup.fromJson(Map<String, dynamic> json) => CrewGroup(
    id: json['id'] as String,
    name: json['name'] as String,
    inviteCode: json['invite_code'] as String,
    ownerId: json['owner_id'] as String,
    maxMembers: json['max_members'] as int? ?? 20,
    createdAt: DateTime.parse(json['created_at'] as String),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'invite_code': inviteCode,
    'owner_id': ownerId,
    'max_members': maxMembers,
    'created_at': createdAt.toIso8601String(),
  };

  CrewGroup copyWith({String? name, String? inviteCode}) => CrewGroup(
    id: id,
    name: name ?? this.name,
    inviteCode: inviteCode ?? this.inviteCode,
    ownerId: ownerId,
    maxMembers: maxMembers,
    createdAt: createdAt,
  );
}

class CrewMember {
  final String groupId;
  final String userId;
  final String displayName;
  final String role;
  final DateTime joinedAt;
  final int totalWorkouts;
  final List<int> earnedMilestones;

  const CrewMember({
    required this.groupId,
    required this.userId,
    required this.displayName,
    required this.role,
    required this.joinedAt,
    this.totalWorkouts = 0,
    this.earnedMilestones = const [],
  });

  bool get isOwner => role == 'owner';

  /// Sorted, unique valid workout milestones for this member.
  List<int> get effectiveMilestones {
    final validEarned = _sanitizeMilestones(earnedMilestones);
    if (validEarned.isNotEmpty) return validEarned;
    return milestonesReachedForCount(totalWorkouts);
  }

  /// Highest earned milestone workout count, or `null` if none unlocked.
  int? get highestMilestone =>
      effectiveMilestones.isEmpty ? null : effectiveMilestones.last;

  /// Two-letter monogram for avatar discs.
  String get initials {
    final parts = displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      final first = parts.first;
      return first.substring(0, first.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  CrewMember copyWith({
    String? displayName,
    String? role,
    int? totalWorkouts,
    List<int>? earnedMilestones,
  }) => CrewMember(
    groupId: groupId,
    userId: userId,
    displayName: displayName ?? this.displayName,
    role: role ?? this.role,
    joinedAt: joinedAt,
    totalWorkouts: totalWorkouts ?? this.totalWorkouts,
    earnedMilestones: earnedMilestones ?? this.earnedMilestones,
  );

  factory CrewMember.fromJson(Map<String, dynamic> json) => CrewMember(
    groupId: json['group_id'] as String,
    userId: json['user_id'] as String,
    displayName: json['display_name'] as String,
    role: json['role'] as String? ?? 'member',
    joinedAt: DateTime.parse(json['joined_at'] as String),
    totalWorkouts: (json['total_workouts'] as num?)?.toInt() ?? 0,
    earnedMilestones: _parseMilestones(json['earned_milestones']),
  );

  Map<String, dynamic> toJson() => {
    'group_id': groupId,
    'user_id': userId,
    'display_name': displayName,
    'role': role,
    'joined_at': joinedAt.toIso8601String(),
    'total_workouts': totalWorkouts,
    'earned_milestones': effectiveMilestones,
  };
}

class CrewReaction {
  final String activityId;
  final String userId;
  final String emoji;

  const CrewReaction({
    required this.activityId,
    required this.userId,
    required this.emoji,
  });

  factory CrewReaction.fromJson(Map<String, dynamic> json) => CrewReaction(
    activityId: json['activity_id'] as String,
    userId: json['user_id'] as String,
    emoji: json['emoji'] as String,
  );

  Map<String, dynamic> toJson() => {
    'activity_id': activityId,
    'user_id': userId,
    'emoji': emoji,
  };
}

class CrewActivity {
  final String id;
  final String groupId;
  final String userId;
  final int localSessionId;
  final String displayName;
  final String programName;
  final String dayName;
  final CrewWorkoutKind workoutKind;
  final int durationMinutes;
  final int totalSets;
  final double totalVolumeKg;
  final double distanceMeters;
  final String? topLiftSummary;
  final int streakDays;
  final DateTime finishedAt;
  final List<CrewReaction> reactions;
  final int totalWorkouts;
  final List<int> earnedMilestones;
  final int? unlockedMilestone;

  const CrewActivity({
    required this.id,
    required this.groupId,
    required this.userId,
    required this.localSessionId,
    required this.displayName,
    required this.programName,
    required this.dayName,
    required this.workoutKind,
    required this.durationMinutes,
    required this.totalSets,
    required this.totalVolumeKg,
    required this.distanceMeters,
    this.topLiftSummary,
    required this.streakDays,
    required this.finishedAt,
    this.reactions = const [],
    this.totalWorkouts = 0,
    this.earnedMilestones = const [],
    this.unlockedMilestone,
  });

  int reactionCount(String emoji) =>
      reactions.where((r) => r.emoji == emoji).length;

  bool hasReacted(String emoji, String? currentUserId) =>
      currentUserId != null &&
      reactions.any((r) => r.emoji == emoji && r.userId == currentUserId);

  CrewActivity copyWith({
    List<CrewReaction>? reactions,
    int? totalWorkouts,
    List<int>? earnedMilestones,
    int? unlockedMilestone,
  }) => CrewActivity(
    id: id,
    groupId: groupId,
    userId: userId,
    localSessionId: localSessionId,
    displayName: displayName,
    programName: programName,
    dayName: dayName,
    workoutKind: workoutKind,
    durationMinutes: durationMinutes,
    totalSets: totalSets,
    totalVolumeKg: totalVolumeKg,
    distanceMeters: distanceMeters,
    topLiftSummary: topLiftSummary,
    streakDays: streakDays,
    finishedAt: finishedAt,
    reactions: reactions ?? this.reactions,
    totalWorkouts: totalWorkouts ?? this.totalWorkouts,
    earnedMilestones: earnedMilestones ?? this.earnedMilestones,
    unlockedMilestone: unlockedMilestone ?? this.unlockedMilestone,
  );

  factory CrewActivity.fromJson(
    Map<String, dynamic> json, {
    List<CrewReaction>? reactions,
  }) {
    final resolvedReactions =
        reactions ??
        [
          for (final raw in (json['reactions'] as List<dynamic>? ?? const []))
            CrewReaction.fromJson(Map<String, dynamic>.from(raw as Map)),
        ];
    return CrewActivity(
      id: json['id'] as String,
      groupId: json['group_id'] as String,
      userId: json['user_id'] as String,
      localSessionId: json['local_session_id'] as int,
      displayName: json['display_name'] as String,
      programName: json['program_name'] as String? ?? '',
      dayName: json['day_name'] as String,
      workoutKind: CrewWorkoutKind.fromWire(json['workout_kind'] as String?),
      durationMinutes: json['duration_minutes'] as int? ?? 0,
      totalSets: json['total_sets'] as int? ?? 0,
      totalVolumeKg: (json['total_volume_kg'] as num?)?.toDouble() ?? 0,
      distanceMeters: (json['distance_meters'] as num?)?.toDouble() ?? 0,
      topLiftSummary: json['top_lift_summary'] as String?,
      streakDays: json['streak_days'] as int? ?? 0,
      finishedAt: DateTime.parse(json['finished_at'] as String),
      reactions: resolvedReactions,
      totalWorkouts: (json['total_workouts'] as num?)?.toInt() ?? 0,
      earnedMilestones: _parseMilestones(json['earned_milestones']),
      unlockedMilestone: _parseUnlockedMilestone(json['unlocked_milestone']),
    );
  }

  Map<String, dynamic> toJson() {
    final validUnlocked =
        unlockedMilestone != null && isWorkoutMilestone(unlockedMilestone!)
        ? unlockedMilestone
        : null;
    return {
      'id': id,
      'group_id': groupId,
      'user_id': userId,
      'local_session_id': localSessionId,
      'display_name': displayName,
      'program_name': programName,
      'day_name': dayName,
      'workout_kind': workoutKind.wireValue,
      'duration_minutes': durationMinutes,
      'total_sets': totalSets,
      'total_volume_kg': totalVolumeKg,
      'distance_meters': distanceMeters,
      'top_lift_summary': topLiftSummary,
      'streak_days': streakDays,
      'finished_at': finishedAt.toIso8601String(),
      'reactions': [for (final r in reactions) r.toJson()],
      'total_workouts': totalWorkouts,
      'earned_milestones': _sanitizeMilestones(earnedMilestones),
      'unlocked_milestone': validUnlocked,
    };
  }
}

/// Compact workout summary persisted in the local `GroupSyncOutbox` table
/// before being uploaded to each joined group.
class WorkoutActivityPayload {
  final int localSessionId;
  final String programName;
  final String dayName;
  final CrewWorkoutKind workoutKind;
  final int durationMinutes;
  final int totalSets;
  final double totalVolumeKg;
  final double distanceMeters;
  final String? topLiftSummary;
  final int streakDays;
  final DateTime finishedAt;
  final int totalWorkouts;
  final List<int> earnedMilestones;
  final int? unlockedMilestone;

  const WorkoutActivityPayload({
    required this.localSessionId,
    required this.programName,
    required this.dayName,
    required this.workoutKind,
    required this.durationMinutes,
    required this.totalSets,
    required this.totalVolumeKg,
    required this.distanceMeters,
    this.topLiftSummary,
    required this.streakDays,
    required this.finishedAt,
    this.totalWorkouts = 0,
    this.earnedMilestones = const [],
    this.unlockedMilestone,
  });

  /// Builds a routine-agnostic summary from a finished local session and its
  /// logged sets.
  factory WorkoutActivityPayload.fromSessionLogs({
    required WorkoutSession session,
    required List<ExerciseLog> logs,
    required String programName,
    required int streakDays,
    int totalWorkouts = 0,
    List<int> earnedMilestones = const [],
    int? unlockedMilestone,
  }) {
    final finishedAt = session.finishedAt ?? DateTime.now();
    final durationMinutes = finishedAt
        .difference(session.startedAt)
        .inMinutes
        .clamp(0, 600);

    var totalVolume = 0.0;
    var totalDistance = 0.0;
    var weightedSets = 0;
    var timedSets = 0;
    String? topLiftName;
    double topLiftWeight = 0;

    for (final log in logs) {
      final weight = log.weight ?? 0;
      final reps = log.reps ?? 0;
      final distance = log.distanceMeters ?? 0;

      if (weight > 0) {
        weightedSets++;
        totalVolume += weight * (reps > 0 ? reps : 1);
        if (weight > topLiftWeight) {
          topLiftWeight = weight;
          topLiftName = log.exerciseName;
        }
      }
      if (distance > 0) {
        totalDistance += distance;
      }
      if (log.logMode == 'time') {
        timedSets++;
      }
    }

    final CrewWorkoutKind kind;
    if (totalDistance > 0 && weightedSets == 0) {
      kind = CrewWorkoutKind.endurance;
    } else if (weightedSets > 0) {
      kind = CrewWorkoutKind.strength;
    } else if (timedSets > 0 ||
        programName.toLowerCase().contains('mobility')) {
      kind = CrewWorkoutKind.mobility;
    } else {
      kind = CrewWorkoutKind.general;
    }

    String? topLiftSummary;
    if (topLiftName != null && topLiftWeight > 0) {
      final formattedWeight = topLiftWeight == topLiftWeight.roundToDouble()
          ? topLiftWeight.toStringAsFixed(0)
          : topLiftWeight.toStringAsFixed(1);
      topLiftSummary = '$topLiftName · $formattedWeight kg';
    }

    final sanitizedMilestones = _sanitizeMilestones(earnedMilestones);
    final validUnlocked =
        unlockedMilestone != null && isWorkoutMilestone(unlockedMilestone)
        ? unlockedMilestone
        : null;

    return WorkoutActivityPayload(
      localSessionId: session.id,
      programName: programName,
      dayName: session.dayName,
      workoutKind: kind,
      durationMinutes: durationMinutes,
      totalSets: logs.length,
      totalVolumeKg: totalVolume,
      distanceMeters: totalDistance,
      topLiftSummary: topLiftSummary,
      streakDays: streakDays,
      finishedAt: finishedAt,
      totalWorkouts: totalWorkouts,
      earnedMilestones: sanitizedMilestones,
      unlockedMilestone: validUnlocked,
    );
  }

  Map<String, dynamic> toJson() {
    final validUnlocked =
        unlockedMilestone != null && isWorkoutMilestone(unlockedMilestone!)
        ? unlockedMilestone
        : null;
    return {
      'localSessionId': localSessionId,
      'programName': programName,
      'dayName': dayName,
      'workoutKind': workoutKind.wireValue,
      'durationMinutes': durationMinutes,
      'totalSets': totalSets,
      'totalVolumeKg': totalVolumeKg,
      'distanceMeters': distanceMeters,
      'topLiftSummary': topLiftSummary,
      'streakDays': streakDays,
      'finishedAt': finishedAt.toIso8601String(),
      'totalWorkouts': totalWorkouts,
      'earnedMilestones': _sanitizeMilestones(earnedMilestones),
      'unlockedMilestone': validUnlocked,
    };
  }

  factory WorkoutActivityPayload.fromJson(Map<String, dynamic> json) =>
      WorkoutActivityPayload(
        localSessionId: json['localSessionId'] as int,
        programName: json['programName'] as String? ?? '',
        dayName: json['dayName'] as String,
        workoutKind: CrewWorkoutKind.fromWire(json['workoutKind'] as String?),
        durationMinutes: json['durationMinutes'] as int? ?? 0,
        totalSets: json['totalSets'] as int? ?? 0,
        totalVolumeKg: (json['totalVolumeKg'] as num?)?.toDouble() ?? 0,
        distanceMeters: (json['distanceMeters'] as num?)?.toDouble() ?? 0,
        topLiftSummary: json['topLiftSummary'] as String?,
        streakDays: json['streakDays'] as int? ?? 0,
        finishedAt: DateTime.parse(json['finishedAt'] as String),
        totalWorkouts: (json['totalWorkouts'] as num?)?.toInt() ?? 0,
        earnedMilestones: _parseMilestones(json['earnedMilestones']),
        unlockedMilestone: _parseUnlockedMilestone(json['unlockedMilestone']),
      );
}

/// One member's weekly consistency summary for the Crew screen.
class WeeklyCrewStanding {
  final CrewMember member;

  /// Weekdays (1 = Mon .. 7 = Sun) trained in the current week.
  final Set<int> trainedWeekdays;
  final int sessionsThisWeek;
  final int latestStreak;
  final DateTime? lastActivityAt;
  final int totalWorkouts;
  final List<int> earnedMilestones;

  const WeeklyCrewStanding({
    required this.member,
    required this.trainedWeekdays,
    required this.sessionsThisWeek,
    required this.latestStreak,
    this.lastActivityAt,
    this.totalWorkouts = 0,
    this.earnedMilestones = const [],
  });

  int? get highestMilestone =>
      earnedMilestones.isEmpty ? null : earnedMilestones.last;
}

/// Computes weekly consistency standings for [members] from [activities].
List<WeeklyCrewStanding> computeWeeklyStandings({
  required List<CrewMember> members,
  required List<CrewActivity> activities,
  required DateTime now,
  String? currentUserId,
  int? currentUserTotalWorkouts,
  List<int>? currentUserMilestones,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final weekStart = today.subtract(Duration(days: today.weekday - 1));

  final standings = <WeeklyCrewStanding>[];
  for (final member in members) {
    final mine = activities.where((a) => a.userId == member.userId).toList()
      ..sort((a, b) => b.finishedAt.compareTo(a.finishedAt));

    final trainedWeekdays = <int>{};
    var sessionsThisWeek = 0;
    var resolvedTotalWorkouts = member.totalWorkouts;
    final milestoneSet = <int>{
      ...member.effectiveMilestones,
      ...milestonesReachedForCount(member.totalWorkouts),
    };

    for (final activity in mine) {
      final local = activity.finishedAt.toLocal();
      if (!local.isBefore(weekStart)) {
        sessionsThisWeek++;
        trainedWeekdays.add(local.weekday);
      }
      resolvedTotalWorkouts = math.max(
        resolvedTotalWorkouts,
        activity.totalWorkouts,
      );
      milestoneSet.addAll(activity.earnedMilestones.where(isWorkoutMilestone));
      milestoneSet.addAll(milestonesReachedForCount(activity.totalWorkouts));
      final unlocked = activity.unlockedMilestone;
      if (unlocked != null && isWorkoutMilestone(unlocked)) {
        milestoneSet.add(unlocked);
      }
    }

    if (currentUserId != null && member.userId == currentUserId) {
      if (currentUserTotalWorkouts != null) {
        resolvedTotalWorkouts = math.max(
          resolvedTotalWorkouts,
          currentUserTotalWorkouts,
        );
        milestoneSet.addAll(
          milestonesReachedForCount(currentUserTotalWorkouts),
        );
      }
      if (currentUserMilestones != null) {
        milestoneSet.addAll(currentUserMilestones.where(isWorkoutMilestone));
      }
    }

    final resolvedMilestones = milestoneSet.toList()..sort();

    standings.add(
      WeeklyCrewStanding(
        member: member,
        trainedWeekdays: trainedWeekdays,
        sessionsThisWeek: sessionsThisWeek,
        latestStreak: mine.isEmpty ? 0 : mine.first.streakDays,
        lastActivityAt: mine.isEmpty ? null : mine.first.finishedAt,
        totalWorkouts: resolvedTotalWorkouts,
        earnedMilestones: resolvedMilestones,
      ),
    );
  }

  standings.sort((a, b) {
    final daysCompare = b.trainedWeekdays.length.compareTo(
      a.trainedWeekdays.length,
    );
    if (daysCompare != 0) return daysCompare;
    final sessionsCompare = b.sessionsThisWeek.compareTo(a.sessionsThisWeek);
    if (sessionsCompare != 0) return sessionsCompare;
    return a.member.displayName.compareTo(b.member.displayName);
  });
  return standings;
}
