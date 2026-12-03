import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/utils/workout_estimate.dart';
import '../../data/database/app_database.dart';
import '../../data/models/program_model.dart';
import '../../main.dart';

const selectedProgramPreferenceKey = 'selected_program_id';

/// Overridden at startup with the stored value so the first frame already
/// shows the last-used track, or `null` when no track has been selected yet.
final initialProgramIdProvider = Provider<String?>((ref) => null);

class SelectedProgramNotifier extends Notifier<String?> {
  @override
  String? build() => ref.watch(initialProgramIdProvider);

  Future<void> select(String? programId) async {
    state = programId;
    final preferences = await SharedPreferences.getInstance();
    if (programId == null || programId.isEmpty) {
      await preferences.remove(selectedProgramPreferenceKey);
    } else {
      await preferences.setString(selectedProgramPreferenceKey, programId);
    }
  }
}

final selectedProgramIdProvider =
    NotifierProvider<SelectedProgramNotifier, String?>(
      SelectedProgramNotifier.new,
    );

final availableProgramsProvider = FutureProvider<List<ProgramModel>>((ref) {
  return ref.watch(programRepositoryProvider).getSavedTracks();
});

/// Alias for [availableProgramsProvider].
final savedTracksProvider = availableProgramsProvider;

final currentProgramProvider = FutureProvider<ProgramModel?>((ref) async {
  final programId = ref.watch(selectedProgramIdProvider);
  if (programId == null || programId.isEmpty) return null;
  return ref.watch(programRepositoryProvider).getSavedTrackById(programId);
});

final programByIdProvider = FutureProvider.family<ProgramModel?, String>((
  ref,
  programId,
) async {
  final current = await ref.watch(currentProgramProvider.future);
  if (current?.programId == programId) return current;
  return ref.watch(programRepositoryProvider).getSavedTrackById(programId);
});

final selectedDayIdProvider = StateProvider<String?>((ref) => null);

final completedWorkoutSessionsProvider = FutureProvider<List<WorkoutSession>>((
  ref,
) async {
  final programId = ref.watch(selectedProgramIdProvider);
  if (programId == null || programId.isEmpty) return const [];
  final sessions = await ref
      .watch(workoutRepositoryProvider)
      .getCompletedSessions();
  return sessions.where((session) => session.programId == programId).toList();
});

class NextWorkoutInfo {
  final String programId;
  final String dayId;
  final String dayName;
  final int weekNumber;
  final int cycleNumber;
  final bool isRepeatingSplit;
  final int exerciseCount;
  final int estimatedMinutes;

  const NextWorkoutInfo({
    required this.programId,
    required this.dayId,
    required this.dayName,
    this.weekNumber = 1,
    this.cycleNumber = 1,
    this.isRepeatingSplit = false,
    this.exerciseCount = 0,
    this.estimatedMinutes = 0,
  });
}

class TrackProgressSnapshot {
  final int cycleNumber;
  final int weekIndex;
  final Set<String> completedDayIds;
  final NextWorkoutInfo? nextWorkout;

  const TrackProgressSnapshot({
    required this.cycleNumber,
    required this.weekIndex,
    required this.completedDayIds,
    required this.nextWorkout,
  });
}

final trackProgressProvider = FutureProvider<TrackProgressSnapshot?>((
  ref,
) async {
  final program = await ref.watch(currentProgramProvider.future);
  if (program == null) return null;
  final sessions = await ref.watch(completedWorkoutSessionsProvider.future);
  return trackProgressFor(program, sessions);
});

/// The next workout day the user hasn't completed yet, so the Home
/// screen's "Start" shortcut always advances instead of always starting
/// week 1 day 1.
final nextWorkoutDayProvider = FutureProvider<NextWorkoutInfo?>((ref) async {
  final progress = await ref.watch(trackProgressProvider.future);
  return progress?.nextWorkout;
});

TrackProgressSnapshot trackProgressFor(
  ProgramModel program,
  List<WorkoutSession> sessions,
) {
  if (program.weeks.isEmpty) {
    return const TrackProgressSnapshot(
      cycleNumber: 1,
      weekIndex: 0,
      completedDayIds: {},
      nextWorkout: null,
    );
  }

  if (program.isRepeatingSplit) {
    final week = program.weeks.first;
    final trainingDays = week.trainingDays;
    if (trainingDays.isEmpty) {
      return const TrackProgressSnapshot(
        cycleNumber: 1,
        weekIndex: 0,
        completedDayIds: {},
        nextWorkout: null,
      );
    }

    final trainingIds = {for (final d in trainingDays) d.id};
    final chronologicalSessions =
        sessions.where((s) => s.programId == program.programId).toList()
          ..sort((a, b) {
            final cmp = a.startedAt.compareTo(b.startedAt);
            return cmp != 0 ? cmp : a.id.compareTo(b.id);
          });

    var cycle = 1;
    final done = <String>{};
    for (final s in chronologicalSessions) {
      if (!trainingIds.contains(s.dayId)) continue;
      done.add(s.dayId);
      if (trainingIds.isNotEmpty && trainingIds.every(done.contains)) {
        cycle++;
        done.clear();
      }
    }

    final nextDay = trainingDays.firstWhere(
      (day) => !done.contains(day.id),
      orElse: () => trainingDays.first,
    );

    return TrackProgressSnapshot(
      cycleNumber: cycle,
      weekIndex: 0,
      completedDayIds: Set<String>.unmodifiable(done),
      nextWorkout: NextWorkoutInfo(
        programId: program.programId,
        dayId: nextDay.id,
        dayName: nextDay.name,
        weekNumber: week.number,
        cycleNumber: cycle,
        isRepeatingSplit: true,
        exerciseCount: nextDay.blocks.fold<int>(
          0,
          (total, block) => total + block.exercises.length,
        ),
        estimatedMinutes: estimateWorkoutMinutes(nextDay),
      ),
    );
  }

  final weekIndex = activeWeekIndex(program, sessions);
  final week = program.weeks[weekIndex];
  final trainingDays = week.trainingDays;
  final completedDayIds = sessions
      .where((session) => session.weekId == week.id)
      .map((session) => session.dayId)
      .toSet();

  if (trainingDays.isEmpty) {
    return TrackProgressSnapshot(
      cycleNumber: weekIndex + 1,
      weekIndex: weekIndex,
      completedDayIds: completedDayIds,
      nextWorkout: null,
    );
  }

  final nextDay = trainingDays.firstWhere(
    (day) => !completedDayIds.contains(day.id),
    orElse: () => trainingDays.first,
  );

  return TrackProgressSnapshot(
    cycleNumber: weekIndex + 1,
    weekIndex: weekIndex,
    completedDayIds: completedDayIds,
    nextWorkout: NextWorkoutInfo(
      programId: program.programId,
      dayId: nextDay.id,
      dayName: nextDay.name,
      weekNumber: week.number,
      cycleNumber: weekIndex + 1,
      isRepeatingSplit: false,
      exerciseCount: nextDay.blocks.fold<int>(
        0,
        (total, block) => total + block.exercises.length,
      ),
      estimatedMinutes: estimateWorkoutMinutes(nextDay),
    ),
  );
}

NextWorkoutInfo? nextWorkoutFor(
  ProgramModel program,
  List<WorkoutSession> sessions,
) => trackProgressFor(program, sessions).nextWorkout;

/// The first week with a training day still to do. Rest days have nothing to
/// log, so they never hold a week open.
int activeWeekIndex(ProgramModel program, List<WorkoutSession> sessions) {
  if (program.weeks.isEmpty) return 0;
  for (var weekIndex = 0; weekIndex < program.weeks.length - 1; weekIndex++) {
    final week = program.weeks[weekIndex];
    final completedDays = sessions
        .where((session) => session.weekId == week.id)
        .map((session) => session.dayId)
        .toSet();
    final trainingDays = week.trainingDays;
    if (trainingDays.isEmpty ||
        !trainingDays.every((day) => completedDays.contains(day.id))) {
      return weekIndex;
    }
  }
  return program.weeks.length - 1;
}

/// The exact week holding [dayId] and that day, or `null` if [dayId] is not
/// present in [program] or the program has no weeks/days.
(WeekModel, DayModel)? locateDayOrNull(ProgramModel program, String dayId) {
  for (final week in program.weeks) {
    for (final day in week.days) {
      if (day.id == dayId) return (week, day);
    }
  }
  return null;
}

/// The week holding [dayId] and that day, falling back to the first non-empty
/// week/day when the id is unknown, or `null` if all weeks have no days.
(WeekModel, DayModel)? locateDay(ProgramModel program, String dayId) {
  final exact = locateDayOrNull(program, dayId);
  if (exact != null) return exact;
  for (final week in program.weeks) {
    if (week.days.isNotEmpty) return (week, week.days.first);
  }
  return null;
}
