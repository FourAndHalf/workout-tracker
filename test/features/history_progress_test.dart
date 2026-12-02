import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/repositories/workout_repository.dart';
import 'package:fitness_tracker/features/history/history_screen.dart';
import 'package:fitness_tracker/features/progress/progress_screen.dart';
import 'package:fitness_tracker/main.dart';

void main() {
  late AppDatabase db;
  late WorkoutRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = WorkoutRepository(db);
  });

  tearDown(() => db.close());

  testWidgets('history shows the calendar and logged day details', (
    tester,
  ) async {
    final sessionId = await repository.startSession(
      programId: 'program',
      weekId: 'week',
      dayId: 'day',
      dayName: 'Push day',
    );
    await repository.logExerciseSet(
      sessionId: sessionId,
      blockId: 'block',
      exerciseId: 'press',
      exerciseName: 'Bench press',
      blockType: 'straight',
      logMode: 'weightReps',
      setNumber: 1,
      weight: 60,
      reps: 8,
    );
    await repository.finishSession(sessionId);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [workoutRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(home: HistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Workout History'), findsOneWidget);
  });

  testWidgets('progress shows an empty state before workout logs exist', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [workoutRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(home: ProgressScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Log a workout to see your progress'), findsOneWidget);
  });

  testWidgets(
    'progress shows streak, workout type breakdown, average duration, and calories',
    (tester) async {
      final startedAt = DateTime(2026, 1, 1, 9, 0);
      final finishedAt = startedAt.add(const Duration(minutes: 40));

      final sessionId = await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              programId: 'program',
              weekId: 'week',
              dayId: 'day',
              dayName: 'Push day',
              startedAt: Value(startedAt),
              finishedAt: Value(finishedAt),
            ),
          );
      await db
          .into(db.exerciseLogs)
          .insert(
            ExerciseLogsCompanion.insert(
              sessionId: sessionId,
              blockId: 'block',
              exerciseId: 'press',
              exerciseName: 'Bench press',
              blockType: 'straight',
              logMode: 'weightReps',
              setNumber: 1,
              weight: const Value(60),
              reps: const Value(8),
              loggedAt: Value(startedAt),
            ),
          );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [workoutRepositoryProvider.overrideWithValue(repository)],
          child: const MaterialApp(home: ProgressScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // The summary strip sits at the top: streak and average duration.
      expect(find.text('Day streak'), findsOneWidget);
      expect(find.text('Avg workout'), findsOneWidget);
      expect(find.text('40 min'), findsOneWidget);

      // The remaining cards sit below the fold, so scroll to mount them.
      await tester.scrollUntilVisible(
        find.text('Workout type breakdown'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Push day'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Estimated calories burned'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      // Estimated calories chart.
      expect(find.text('Estimated calories burned'), findsOneWidget);
    },
  );

  testWidgets(
    'strength trend picker only lists weighted high-impact compound exercises',
    (tester) async {
      final sessionId = await repository.startSession(
        programId: 'program',
        weekId: 'week',
        dayId: 'day',
        dayName: 'Upper body',
      );
      await repository.logExerciseSet(
        sessionId: sessionId,
        blockId: 'b1',
        exerciseId: 'bench',
        exerciseName: 'Barbell Bench Press - Medium Grip',
        blockType: 'straight',
        logMode: 'weightReps',
        setNumber: 1,
        weight: 80,
        reps: 8,
      );
      await repository.logExerciseSet(
        sessionId: sessionId,
        blockId: 'b2',
        exerciseId: 'lat_raise',
        exerciseName: 'Side Lateral Raise',
        blockType: 'straight',
        logMode: 'weightReps',
        setNumber: 1,
        weight: 10,
        reps: 15,
      );
      await repository.logExerciseSet(
        sessionId: sessionId,
        blockId: 'b3',
        exerciseId: 'plank',
        exerciseName: 'Plank',
        blockType: 'straight',
        logMode: 'time',
        setNumber: 1,
        durationSeconds: 60,
      );
      await repository.finishSession(sessionId);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [workoutRepositoryProvider.overrideWithValue(repository)],
          child: const MaterialApp(home: ProgressScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Open the Strength trend exercise picker menu.
      await tester.tap(find.text('Barbell Bench Press - Medium Grip'));
      await tester.pumpAndSettle();

      expect(find.text('Barbell Bench Press - Medium Grip'), findsAtLeast(1));
      expect(find.text('Side Lateral Raise'), findsNothing);
      expect(find.text('Plank'), findsNothing);
    },
  );

  testWidgets(
    'progress screen still renders when only non-compound workouts are logged',
    (tester) async {
      final sessionId = await repository.startSession(
        programId: 'program',
        weekId: 'week',
        dayId: 'day',
        dayName: 'Core & arms',
      );
      await repository.logExerciseSet(
        sessionId: sessionId,
        blockId: 'b1',
        exerciseId: 'plank',
        exerciseName: 'Plank',
        blockType: 'straight',
        logMode: 'time',
        setNumber: 1,
        durationSeconds: 60,
      );
      await repository.logExerciseSet(
        sessionId: sessionId,
        blockId: 'b2',
        exerciseId: 'curls',
        exerciseName: 'Hammer Curls',
        blockType: 'straight',
        logMode: 'weightReps',
        setNumber: 1,
        weight: 12,
        reps: 12,
      );
      await repository.finishSession(sessionId);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [workoutRepositoryProvider.overrideWithValue(repository)],
          child: const MaterialApp(home: ProgressScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Day streak'), findsOneWidget);
      expect(find.text('Strength trend'), findsOneWidget);
      expect(
        find.text('Log a weighted compound lift to track strength'),
        findsOneWidget,
      );
    },
  );
}
