import 'package:flutter_test/flutter_test.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/features/program/program_providers.dart';

void main() {
  test('active week advances only after every day is completed', () {
    final program = ProgramModel(
      schemaVersion: 1,
      programId: 'program',
      programName: 'Program',
      weeks: [
        WeekModel(
          number: 1,
          id: 'w1',
          title: 'Week 1',
          days: [
            DayModel(id: 'w1-d1', name: 'Day 1', order: 1, blocks: []),
            DayModel(id: 'w1-d2', name: 'Day 2', order: 2, blocks: []),
          ],
        ),
        WeekModel(
          number: 2,
          id: 'w2',
          title: 'Week 2',
          days: [DayModel(id: 'w2-d1', name: 'Day 1', order: 1, blocks: [])],
        ),
      ],
    );

    WorkoutSession session(String weekId, String dayId) => WorkoutSession(
      id: dayId.hashCode,
      programId: 'program',
      weekId: weekId,
      dayId: dayId,
      dayName: dayId,
      startedAt: DateTime(2026),
      finishedAt: DateTime(2026),
    );

    expect(activeWeekIndex(program, [session('w1', 'w1-d1')]), 0);
    expect(
      activeWeekIndex(program, [
        session('w1', 'w1-d1'),
        session('w1', 'w1-d2'),
      ]),
      1,
    );
  });

  group('nextWorkoutFor', () {
    final program = ProgramModel(
      schemaVersion: 1,
      programId: 'program',
      programName: 'Program',
      weeks: [
        WeekModel(
          number: 1,
          id: 'w1',
          title: 'Week 1',
          days: [
            DayModel(id: 'w1-arms', name: 'Arms', order: 1, blocks: []),
            DayModel(id: 'w1-legs', name: 'Legs', order: 2, blocks: []),
          ],
        ),
        WeekModel(
          number: 2,
          id: 'w2',
          title: 'Week 2',
          days: [DayModel(id: 'w2-arms', name: 'Arms', order: 1, blocks: [])],
        ),
      ],
    );

    WorkoutSession session(String weekId, String dayId) => WorkoutSession(
      id: dayId.hashCode,
      programId: 'program',
      weekId: weekId,
      dayId: dayId,
      dayName: dayId,
      startedAt: DateTime(2026),
      finishedAt: DateTime(2026),
    );

    test('suggests the first day when nothing is completed', () {
      final next = nextWorkoutFor(program, []);
      expect(next?.dayId, 'w1-arms');
    });

    test('advances to the next day once the first is completed', () {
      final next = nextWorkoutFor(program, [session('w1', 'w1-arms')]);
      expect(next?.dayId, 'w1-legs');
    });

    test('advances into the next week once the current week is done', () {
      final next = nextWorkoutFor(program, [
        session('w1', 'w1-arms'),
        session('w1', 'w1-legs'),
      ]);
      expect(next?.dayId, 'w2-arms');
    });

    test('re-suggests the last week\'s day once the whole program is done', () {
      final next = nextWorkoutFor(program, [
        session('w1', 'w1-arms'),
        session('w1', 'w1-legs'),
        session('w2', 'w2-arms'),
      ]);
      expect(next?.dayId, 'w2-arms');
    });
  });

  group('repeating split cycle progression', () {
    final split = ProgramModel(
      schemaVersion: 1,
      programId: 'custom-split',
      programName: 'Upper / Lower Split',
      isRepeatingSplit: true,
      trackKind: 'split',
      weeks: [
        WeekModel(
          number: 1,
          id: 'w1',
          title: 'Cycle',
          days: [
            DayModel(id: 'd-upper', name: 'Upper', order: 1, blocks: const []),
            DayModel(
              id: 'd-rest',
              name: 'Rest',
              order: 2,
              type: 'rest',
              blocks: const [],
            ),
            DayModel(id: 'd-lower', name: 'Lower', order: 3, blocks: const []),
          ],
        ),
      ],
    );

    WorkoutSession splitSession(
      int id,
      String dayId,
      DateTime startedAt, {
      String programId = 'custom-split',
    }) => WorkoutSession(
      id: id,
      programId: programId,
      weekId: 'w1',
      dayId: dayId,
      dayName: dayId,
      startedAt: startedAt,
      finishedAt: startedAt.add(const Duration(minutes: 40)),
    );

    test('starts in Cycle 1 and skips rest days', () {
      final snap = trackProgressFor(split, const []);
      expect(snap.cycleNumber, 1);
      expect(snap.weekIndex, 0);
      expect(snap.completedDayIds, isEmpty);
      expect(snap.nextWorkout?.dayId, 'd-upper');
      expect(snap.nextWorkout?.isRepeatingSplit, isTrue);
      expect(snap.nextWorkout?.cycleNumber, 1);
    });

    test('advances within Cycle 1 and resets to Cycle 2 after all days complete', () {
      final s1 = splitSession(1, 'd-upper', DateTime(2026, 1, 1));
      final midCycle1 = trackProgressFor(split, [s1]);
      expect(midCycle1.cycleNumber, 1);
      expect(midCycle1.completedDayIds, {'d-upper'});
      expect(midCycle1.nextWorkout?.dayId, 'd-lower');

      final s2 = splitSession(2, 'd-lower', DateTime(2026, 1, 3));
      final startCycle2 = trackProgressFor(split, [s1, s2]);
      expect(startCycle2.cycleNumber, 2);
      expect(startCycle2.completedDayIds, isEmpty);
      expect(startCycle2.nextWorkout?.dayId, 'd-upper');
      expect(startCycle2.nextWorkout?.cycleNumber, 2);

      // Out-of-order completion in Cycle 2 still tracks remaining day and ignores other programs.
      final otherProgram = splitSession(
        99,
        'd-upper',
        DateTime(2026, 1, 4),
        programId: 'other-track',
      );
      final s3 = splitSession(3, 'd-lower', DateTime(2026, 1, 5));
      final midCycle2 = trackProgressFor(split, [s2, s3, otherProgram, s1]);
      expect(midCycle2.cycleNumber, 2);
      expect(midCycle2.completedDayIds, {'d-lower'});
      expect(midCycle2.nextWorkout?.dayId, 'd-upper');

      final s4 = splitSession(4, 'd-upper', DateTime(2026, 1, 7));
      final startCycle3 = trackProgressFor(split, [s1, s2, s3, s4]);
      expect(startCycle3.cycleNumber, 3);
      expect(startCycle3.completedDayIds, isEmpty);
      expect(startCycle3.nextWorkout?.dayId, 'd-upper');
    });
  });

  group('empty weeks, days, and missing dayId guards', () {
    final emptyWeeksProgram = ProgramModel(
      schemaVersion: 1,
      programId: 'empty-weeks',
      programName: 'Empty',
      weeks: [],
    );

    final restOnlyProgram = ProgramModel(
      schemaVersion: 1,
      programId: 'rest-only',
      programName: 'Rest Only',
      weeks: [
        WeekModel(
          number: 1,
          id: 'w1',
          title: 'Week 1',
          days: [
            DayModel(
              id: 'rest-1',
              name: 'Rest',
              order: 1,
              type: 'rest',
              blocks: [],
            ),
          ],
        ),
      ],
    );

    test('handles empty weeks without throwing', () {
      expect(activeWeekIndex(emptyWeeksProgram, const []), 0);
      expect(nextWorkoutFor(emptyWeeksProgram, const []), isNull);
      final snap = trackProgressFor(emptyWeeksProgram, const []);
      expect(snap.cycleNumber, 1);
      expect(snap.weekIndex, 0);
      expect(snap.completedDayIds, isEmpty);
      expect(snap.nextWorkout, isNull);
      expect(locateDayOrNull(emptyWeeksProgram, 'missing'), isNull);
      expect(locateDay(emptyWeeksProgram, 'missing'), isNull);
    });

    test('handles rest-only weeks and missing dayId safely', () {
      expect(nextWorkoutFor(restOnlyProgram, const []), isNull);
      expect(locateDayOrNull(restOnlyProgram, 'missing'), isNull);
      final located = locateDayOrNull(restOnlyProgram, 'rest-1');
      expect(located, isNotNull);
      expect(located!.$2.id, 'rest-1');
    });
  });
}
