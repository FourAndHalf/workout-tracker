import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/library_model.dart';
import 'package:fitness_tracker/features/progress/strength_exercises.dart';
import 'package:flutter_test/flutter_test.dart';

ExerciseLog _log({
  required int id,
  required String name,
  double? weight,
  String logMode = 'weightReps',
  DateTime? at,
}) => ExerciseLog(
  id: id,
  sessionId: 1,
  blockId: 'b',
  exerciseId: name.toLowerCase().replaceAll(' ', '_'),
  exerciseName: name,
  blockType: 'straight',
  logMode: logMode,
  setNumber: 1,
  weight: weight,
  reps: 8,
  targetReps: 8,
  hitFailure: false,
  durationSeconds: null,
  distanceMeters: null,
  notes: null,
  loggedAt: at ?? DateTime(2026, 10, 10, 9),
);

LibraryExercise _libExercise(
  String id,
  String name, {
  required String mechanic,
  String equipment = 'Barbell',
}) => LibraryExercise(
  id: id,
  name: name,
  equipment: equipment,
  level: 'intermediate',
  mechanic: mechanic,
  primary: const [],
  secondary: const [],
  cue: '',
  steps: const [],
  images: const [],
  timed: false,
);

void main() {
  final sampleLibrary = LibraryModel(
    photoCredit: '',
    picksCredit: '',
    references: const [],
    muscles: const [],
    exercises: {
      'barbell_squat': _libExercise(
        'barbell_squat',
        'Barbell Squat',
        mechanic: 'compound',
      ),
      'barbell_bench': _libExercise(
        'barbell_bench',
        'Barbell Bench Press - Medium Grip',
        mechanic: 'compound',
      ),
      'face_pull': _libExercise(
        'face_pull',
        'Face Pull',
        mechanic: 'compound',
        equipment: 'Cable',
      ),
      'side_lateral_raise': _libExercise(
        'side_lateral_raise',
        'Side Lateral Raise',
        mechanic: 'isolation',
        equipment: 'Dumbbells',
      ),
      'hammer_curls': _libExercise(
        'hammer_curls',
        'Hammer Curls',
        mechanic: 'isolation',
        equipment: 'Dumbbells',
      ),
      'triceps_pushdown': _libExercise(
        'triceps_pushdown',
        'Triceps Pushdown - Rope Attachment',
        mechanic: 'isolation',
        equipment: 'Cable',
      ),
    },
  );

  test('excludes unweighted, zero-weight, timed, and distance logs', () {
    final logs = [
      _log(id: 1, name: 'Barbell Squat', weight: 100),
      _log(id: 2, name: 'Pushups', weight: null, logMode: 'repsOnly'),
      _log(id: 3, name: 'Pullups', weight: 0, logMode: 'repsOnly'),
      _log(id: 4, name: 'Plank', weight: null, logMode: 'time'),
      _log(id: 5, name: 'Easy Run', weight: 5, logMode: 'distance'),
      _log(id: 6, name: 'Deep Squat Hold', weight: 10, logMode: 'time'),
    ];

    expect(strengthTrendExerciseNames(logs, library: sampleLibrary), [
      'Barbell Squat',
    ]);
  });

  test('keeps weighted high-impact compounds and drops isolations', () {
    final logs = [
      _log(id: 1, name: 'Barbell Squat', weight: 100),
      _log(id: 2, name: 'Barbell Bench Press - Medium Grip', weight: 80),
      _log(id: 3, name: 'Romanian Deadlift', weight: 90),
      _log(id: 4, name: 'Seated Cable Rows', weight: 65),
      _log(id: 5, name: 'Side Lateral Raise', weight: 10),
      _log(id: 6, name: 'Hammer Curls', weight: 14),
      _log(id: 7, name: 'Triceps Pushdown - Rope Attachment', weight: 25),
      _log(id: 8, name: 'Face Pull', weight: 20),
      _log(id: 9, name: 'Seated Calf Raise', weight: 40),
      _log(id: 10, name: 'Leg Extensions', weight: 50),
      _log(id: 11, name: 'Cable Crunch', weight: 35),
      _log(id: 12, name: 'Dumbbell Shrug', weight: 30),
    ];

    expect(
      strengthTrendExerciseNames(logs, library: sampleLibrary),
      unorderedEquals([
        'Barbell Squat',
        'Barbell Bench Press - Medium Grip',
        'Romanian Deadlift',
        'Seated Cable Rows',
      ]),
    );
  });

  test(
    'orders by distinct weighted days desc, then max weight desc, then name',
    () {
      final logs = [
        // Bench Press: 3 distinct weighted days, max 85
        _log(id: 1, name: 'Bench Press', weight: 80, at: DateTime(2026, 10, 1)),
        _log(
          id: 2,
          name: 'Bench Press',
          weight: 82.5,
          at: DateTime(2026, 10, 5),
        ),
        _log(
          id: 3,
          name: 'Bench Press',
          weight: 85,
          at: DateTime(2026, 10, 10),
        ),
        // Squat: 2 distinct weighted days (two sets on same day count as 1 day), max 120
        _log(
          id: 4,
          name: 'Barbell Squat',
          weight: 110,
          at: DateTime(2026, 10, 2),
        ),
        _log(
          id: 5,
          name: 'Barbell Squat',
          weight: 115,
          at: DateTime(2026, 10, 2, 10),
        ),
        _log(
          id: 6,
          name: 'Barbell Squat',
          weight: 120,
          at: DateTime(2026, 10, 9),
        ),
        // Overhead Press: 2 distinct weighted days, max 50
        _log(
          id: 7,
          name: 'Overhead Press',
          weight: 45,
          at: DateTime(2026, 10, 3),
        ),
        _log(
          id: 8,
          name: 'Overhead Press',
          weight: 50,
          at: DateTime(2026, 10, 8),
        ),
        // Bent Over Barbell Row: 1 day, max 70
        _log(
          id: 9,
          name: 'Bent Over Barbell Row',
          weight: 70,
          at: DateTime(2026, 10, 4),
        ),
      ];

      expect(strengthTrendExerciseNames(logs), [
        'Bench Press',
        'Barbell Squat',
        'Overhead Press',
        'Bent Over Barbell Row',
      ]);
    },
  );

  test('handles non-library program exercises accurately', () {
    expect(isHighImpactStrengthExercise('45 Degree DB Press'), isTrue);
    expect(isHighImpactStrengthExercise('1 Arm Row'), isTrue);
    expect(isHighImpactStrengthExercise('Deadlifts'), isTrue);
    expect(isHighImpactStrengthExercise('Barbell Hip Thrust'), isTrue);
    expect(isHighImpactStrengthExercise('Wide-Grip Lat Pulldown'), isTrue);
    expect(isHighImpactStrengthExercise('45 Degree Skull Crushers'), isFalse);
    expect(isHighImpactStrengthExercise('Seated Triceps Press'), isFalse);
    expect(
      isHighImpactStrengthExercise('Around The World (Front Delt Focused)'),
      isFalse,
    );
    expect(
      isHighImpactStrengthExercise('Anterior Tib (on Lying Leg machine)'),
      isFalse,
    );
    expect(isHighImpactStrengthExercise(''), isFalse);
  });
}
