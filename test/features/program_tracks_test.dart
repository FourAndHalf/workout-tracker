import 'package:drift/native.dart';
import 'package:fitness_tracker/core/widgets/accent.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/data/repositories/program_repository.dart';
import 'package:fitness_tracker/data/repositories/workout_repository.dart';
import 'package:fitness_tracker/features/program/program_list_screen.dart';
import 'package:fitness_tracker/features/program/program_providers.dart';
import 'package:fitness_tracker/features/workout/providers/active_workout_session_notifier.dart';
import 'package:fitness_tracker/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<void> completeSession(String programId, String weekId, String dayId) {
    final repo = WorkoutRepository(db);
    return repo
        .startSession(
          programId: programId,
          weekId: weekId,
          dayId: dayId,
          dayName: dayId,
        )
        .then(repo.finishSession);
  }

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 250));
  }

  test('starts with zero initial selection and empty saved tracks', () async {
    final container = makeContainer();
    expect(container.read(selectedProgramIdProvider), isNull);
    expect(await container.read(availableProgramsProvider.future), isEmpty);
    expect(await container.read(currentProgramProvider.future), isNull);
  });

  test('selection persists and clears to SharedPreferences', () async {
    final container = makeContainer();
    expect(container.read(selectedProgramIdProvider), isNull);

    await container
        .read(selectedProgramIdProvider.notifier)
        .select('mobility-10min');

    expect(container.read(selectedProgramIdProvider), 'mobility-10min');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(selectedProgramPreferenceKey), 'mobility-10min');

    await container.read(selectedProgramIdProvider.notifier).select(null);
    expect(container.read(selectedProgramIdProvider), isNull);
    expect(prefs.getString(selectedProgramPreferenceKey), isNull);
  });

  test('progress is tracked separately per track', () async {
    await completeSession('mobility-10min', 'mob-w1', 'mob-w1-routine');
    final container = makeContainer();

    expect(
      await container.read(completedWorkoutSessionsProvider.future),
      isEmpty,
    );

    await container
        .read(selectedProgramIdProvider.notifier)
        .select('mobility-10min');
    final sessions = await container.read(
      completedWorkoutSessionsProvider.future,
    );
    expect(sessions.map((s) => s.dayId), ['mob-w1-routine']);

    await container
        .read(selectedProgramIdProvider.notifier)
        .select('ffts-4week');
    expect(
      await container.read(completedWorkoutSessionsProvider.future),
      isEmpty,
    );
  });

  testWidgets(
    'ProgramListScreen renders empty state on fresh install, switches tracks after enrollment, and returns to empty state when last track removed',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: ProgramListScreen()),
        ),
      );
      await flush(tester);

      expect(find.text('No workout track selected'), findsOneWidget);
      expect(find.text('Browse Workouts & Splits'), findsOneWidget);
      expect(find.text('Create Custom Track'), findsOneWidget);

      // Explicitly enroll two tracks and mark reconciliation sentinel done.
      final repo = ProgramRepository(db);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(ProgramRepository.legacyReconciliationDoneKey, true);
      await tester.runAsync(() async {
        await repo.enrollBundledTrack('ffts-4week');
        await repo.enrollBundledTrack('mobility-10min');
      });

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProgramListScreen)),
      );
      await container
          .read(selectedProgramIdProvider.notifier)
          .select('ffts-4week');
      container.invalidate(availableProgramsProvider);
      container.invalidate(currentProgramProvider);
      await flush(tester);

      expect(find.text('Strength & Hypertrophy'), findsWidgets);
      expect(find.byKey(const ValueKey('track-browse')), findsOneWidget);
      expect(find.byKey(const ValueKey('track-create')), findsOneWidget);
      expect(find.byKey(const ValueKey('track-splits')), findsNothing);

      // Switch to second track.
      final mobilityChip = find.byKey(const ValueKey('track-mobility-10min'));
      await tester.ensureVisible(mobilityChip);
      await tester.tap(mobilityChip);
      await flush(tester);
      expect(find.text('Week 1: "Daily Routine"'), findsOneWidget);

      // Remove mobility-10min -> switches to remaining track (ffts-4week).
      await tester.ensureVisible(
        find.byKey(const ValueKey('track-action-remove')),
      );
      await tester.tap(find.byKey(const ValueKey('track-action-remove')));
      await flush(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await flush(tester);

      expect(container.read(selectedProgramIdProvider), 'ffts-4week');
      expect(find.text('Strength & Hypertrophy'), findsWidgets);
      // Even with 1 track left, + Browse and + Create stay visible.
      expect(find.byKey(const ValueKey('track-browse')), findsOneWidget);
      expect(find.byKey(const ValueKey('track-create')), findsOneWidget);

      // Remove last track -> returns to empty state without re-enrolling.
      await tester.ensureVisible(
        find.byKey(const ValueKey('track-action-remove')),
      );
      await tester.tap(find.byKey(const ValueKey('track-action-remove')));
      await flush(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await flush(tester);

      expect(container.read(selectedProgramIdProvider), isNull);
      expect(find.text('No workout track selected'), findsOneWidget);
      expect(await tester.runAsync(() => repo.getSavedTracks()), isEmpty);
      expect(
        await tester.runAsync(() => repo.reconcileLegacyInstallIfNeeded(prefs)),
        isNull,
      );
      expect(await tester.runAsync(() => repo.getSavedTracks()), isEmpty);
    },
  );

  testWidgets('repeating split shows Cycle header and advances on cycle reset', (
    tester,
  ) async {
    final repo = ProgramRepository(db);
    final split = ProgramModel(
      schemaVersion: 1,
      programId: 'custom-repeat-1',
      programName: 'Custom Push Pull',
      sourceType: 'custom',
      trackKind: 'split',
      isRepeatingSplit: true,
      weeks: [
        WeekModel(
          number: 1,
          id: 'w1',
          title: 'Core Rotation',
          days: [
            DayModel(
              id: 'd1',
              name: 'Push',
              order: 1,
              blocks: [
                BlockModel(
                  id: 'b1',
                  name: 'Press',
                  type: 'straight',
                  targetSets: 3,
                  exercises: [
                    ExerciseModel(
                      id: 'e1',
                      order: 1,
                      name: 'Bench Press',
                      targetSets: 3,
                      logMode: 'weightReps',
                    ),
                  ],
                ),
              ],
            ),
            DayModel(
              id: 'd2',
              name: 'Pull',
              order: 2,
              blocks: [
                BlockModel(
                  id: 'b2',
                  name: 'Row',
                  type: 'straight',
                  targetSets: 3,
                  exercises: [
                    ExerciseModel(
                      id: 'e2',
                      order: 1,
                      name: 'Barbell Row',
                      targetSets: 3,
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

    await tester.runAsync(() => repo.saveCustomTrack(split, bumpVersionIfExists: false));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          initialProgramIdProvider.overrideWithValue('custom-repeat-1'),
        ],
        child: const MaterialApp(home: ProgramListScreen()),
      ),
    );
    await flush(tester);

    expect(find.text('Cycle 1 · Repeating split'), findsOneWidget);
    expect(find.text('0/2 done'), findsOneWidget);

    // Complete Push and Pull -> resets into Cycle 2 with 0/2 done.
    await tester.runAsync(() async {
      await completeSession('custom-repeat-1', 'w1', 'd1');
      await completeSession('custom-repeat-1', 'w1', 'd2');
    });

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ProgramListScreen)),
    );
    container.invalidate(completedWorkoutSessionsProvider);
    await flush(tester);

    expect(find.text('Cycle 2 · Repeating split'), findsOneWidget);
    expect(find.text('0/2 done'), findsOneWidget);
  });

  testWidgets(
    'shows single saved track chip when selectedProgramId is null and keeps at most one Start/Resume button while a workout is active',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = ProgramRepository(db);
      final track = ProgramModel(
        schemaVersion: 1,
        programId: 'custom-single-1',
        programName: 'Solo Track',
        sourceType: 'custom',
        trackKind: 'split',
        isRepeatingSplit: true,
        weeks: [
          WeekModel(
            number: 1,
            id: 'w1',
            title: 'Rotation',
            days: [
              DayModel(
                id: 'd1',
                name: 'Day A',
                order: 1,
                blocks: [
                  BlockModel(
                    id: 'b1',
                    name: 'Press',
                    type: 'straight',
                    targetSets: 3,
                    exercises: [
                      ExerciseModel(
                        id: 'e1',
                        order: 1,
                        name: 'Bench Press',
                        targetSets: 3,
                        logMode: 'weightReps',
                      ),
                    ],
                  ),
                ],
              ),
              DayModel(
                id: 'd2',
                name: 'Day B',
                order: 2,
                blocks: [
                  BlockModel(
                    id: 'b2',
                    name: 'Row',
                    type: 'straight',
                    targetSets: 3,
                    exercises: [
                      ExerciseModel(
                        id: 'e2',
                        order: 1,
                        name: 'Barbell Row',
                        targetSets: 3,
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
      await tester.runAsync(
        () => repo.saveCustomTrack(track, bumpVersionIfExists: false),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: ProgramListScreen()),
        ),
      );
      await flush(tester);

      // Even with 1 saved track and null selection, its chip is visible and selectable.
      expect(find.text('No workout track selected'), findsOneWidget);
      final chip = find.byKey(const ValueKey('track-custom-single-1'));
      expect(chip, findsOneWidget);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await flush(tester);

      expect(find.text('Cycle 1 · Repeating split'), findsOneWidget);
      expect(find.widgetWithText(AccentButton, 'Start'), findsOneWidget);

      // Running an out-of-order day (Day B) shows Resume on Day B and suppresses Start on Day A.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProgramListScreen)),
      );
      container.read(activeWorkoutSessionProvider.notifier).start(
        programId: 'custom-single-1',
        dayId: 'd2',
        dayName: 'Day B',
        startTime: DateTime(2026, 1, 1, 9),
      );
      await flush(tester);

      expect(find.widgetWithText(AccentButton, 'Resume'), findsOneWidget);
      expect(find.widgetWithText(AccentButton, 'Start'), findsNothing);

      // Running a workout on another track suppresses both Start and Resume on this track.
      container.read(activeWorkoutSessionProvider.notifier).start(
        programId: 'other-track',
        dayId: 'd2',
        dayName: 'Other Day',
        startTime: DateTime(2026, 1, 1, 9),
      );
      await flush(tester);

      expect(find.widgetWithText(AccentButton, 'Resume'), findsNothing);
      expect(find.widgetWithText(AccentButton, 'Start'), findsNothing);
    },
  );
}
