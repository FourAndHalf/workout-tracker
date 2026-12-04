import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fitness_tracker/core/theme/app_theme.dart';
import 'package:fitness_tracker/core/widgets/accent.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/library_model.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/data/repositories/program_repository.dart';
import 'package:fitness_tracker/features/explore/explore_providers.dart';
import 'package:fitness_tracker/features/program/builder/exercise_picker_sheet.dart';
import 'package:fitness_tracker/features/program/builder/track_builder_screen.dart';
import 'package:fitness_tracker/features/program/builder/track_builder_state.dart';
import 'package:fitness_tracker/features/program/day_detail_screen.dart';
import 'package:fitness_tracker/features/program/program_providers.dart';
import 'package:fitness_tracker/features/workout/providers/active_workout_session_notifier.dart';
import 'package:fitness_tracker/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _library = LibraryModel.fromJson(
  jsonDecode(File('assets/library/library.json').readAsStringSync())
      as Map<String, dynamic>,
);

ProgramModel _bundledSplit() {
  return ProgramModel.fromJson(
    jsonDecode(
      File('assets/programs/split_gym_full_3.json').readAsStringSync(),
    ) as Map<String, dynamic>,
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump(const Duration(milliseconds: 250));
}

Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  if (finder.evaluate().isEmpty) {
    final scrollable = find.byType(Scrollable).first;
    await tester.drag(scrollable, const Offset(0, 400));
    await tester.pump();
    if (finder.evaluate().isEmpty) {
      await tester.drag(scrollable, const Offset(0, -800));
      await tester.pump();
    }
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await _settle(tester);
}

Future<void> _scrollAndEnterText(
  WidgetTester tester,
  Finder finder,
  String text,
) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.enterText(finder, text);
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TrackDraft unit tests', () {
    test('preserves IDs on edit (clone: false) and mints fresh IDs on clone (clone: true)', () {
      final original = _bundledSplit().copyWith(
        sourceType: 'custom',
        localVersion: 2,
      );

      final editDraft = TrackDraft.fromProgram(original, clone: false);
      expect(editDraft.programId, original.programId);
      expect(editDraft.weeks.first.id, original.weeks.first.id);
      expect(
        editDraft.weeks.first.days.first.id,
        original.weeks.first.days.first.id,
      );
      expect(
        editDraft.weeks.first.days.first.blocks.first.id,
        original.weeks.first.days.first.blocks.first.id,
      );
      expect(
        editDraft.weeks.first.days.first.blocks.first.exercises.first.id,
        original.weeks.first.days.first.blocks.first.exercises.first.id,
      );

      final editedModel = editDraft.toProgramModel(_library);
      expect(editedModel.programId, original.programId);
      expect(editedModel.localVersion, 3);
      expect(editedModel.sourceType, 'custom');
      expect(
        editedModel.weeks.first.days.first.id,
        original.weeks.first.days.first.id,
      );

      final cloneDraft = TrackDraft.fromProgram(original, clone: true);
      expect(cloneDraft.programId, isNot(original.programId));
      expect(cloneDraft.sourceTrackId, original.programId);
      expect(cloneDraft.localVersion, 1);

      final origExIds = original.weeks
          .expand((w) => w.days)
          .expand((d) => d.blocks)
          .expand((b) => b.exercises)
          .map((e) => e.id)
          .toSet();
      final clonedExIds = cloneDraft.weeks
          .expand((w) => w.days)
          .expand((d) => d.blocks)
          .expand((b) => b.exercises)
          .map((e) => e.id)
          .toSet();

      expect(clonedExIds.intersection(origExIds), isEmpty);
      expect(
        cloneDraft.weeks.first.days.first.id,
        isNot(original.weeks.first.days.first.id),
      );
    });

    test('adding the same library exercise twice or duplicating a week mints distinct instance IDs', () {
      final squat = _library.exercises['Barbell_Squat']!;
      final first = ExerciseDraft.fromLibrary(squat, order: 1);
      final second = ExerciseDraft.fromLibrary(squat, order: 2);

      expect(first.libraryId, 'Barbell_Squat');
      expect(second.libraryId, 'Barbell_Squat');
      expect(first.id, isNot('Barbell_Squat'));
      expect(second.id, isNot('Barbell_Squat'));
      expect(first.id, isNot(second.id));

      final week1 = WeekDraft(
        id: 'w1',
        number: 1,
        title: 'Week 1',
        days: [
          DayDraft(
            id: 'd1',
            name: 'Day 1',
            blocks: [
              BlockDraft(
                id: 'b1',
                name: 'Block 1',
                exercises: [first, second],
              ),
            ],
          ),
        ],
      );

      final week2 = week1.duplicate(newNumber: 2);
      expect(week2.id, isNot(week1.id));
      expect(week2.number, 2);
      expect(week2.days.single.id, isNot(week1.days.single.id));
      expect(
        week2.days.single.blocks.single.id,
        isNot(week1.days.single.blocks.single.id),
      );
      expect(
        week2.days.single.blocks.single.exercises[0].id,
        isNot(first.id),
      );
      expect(
        week2.days.single.blocks.single.exercises[1].id,
        isNot(second.id),
      );
      expect(
        week2.days.single.blocks.single.exercises[0].libraryId,
        'Barbell_Squat',
      );
    });

    test('auto-formats prescription across all 6 logModes', () {
      expect(
        formatExercisePrescription(
          logMode: 'weightReps',
          targetSets: 3,
          repsLabel: '8-12',
        ),
        '3 × 8–12',
      );
      expect(
        formatExercisePrescription(
          logMode: 'repsOnly',
          targetSets: 4,
          repScheme: [15, 15, 15, 15],
        ),
        '4 × 15',
      );
      expect(
        formatExercisePrescription(
          logMode: 'failure',
          targetSets: 2,
          repsLabel: '12',
        ),
        '2 × 12',
      );
      expect(
        formatExercisePrescription(
          logMode: 'time',
          targetSets: 1,
          durationSeconds: 45,
        ),
        '45s',
      );
      expect(
        formatExercisePrescription(
          logMode: 'time',
          targetSets: 3,
          durationSeconds: 30,
        ),
        '3 × 30s',
      );
      expect(
        formatExercisePrescription(
          logMode: 'distance',
          targetSets: 1,
          distanceMeters: 5000,
        ),
        '5 km',
      );
      expect(
        formatExercisePrescription(
          logMode: 'distance',
          targetSets: 6,
          distanceMeters: 400,
        ),
        '6 × 400 m',
      );
      expect(
        formatExercisePrescription(
          logMode: 'cumulative',
          targetSets: 2,
          repTarget: 100,
        ),
        '2 sets / Rest Pause to 100 reps',
      );
    });

    test('converts durationMinutes to estimatedDurationSeconds and supports null for Auto', () {
      final draft = TrackDraft(
        programId: 'custom-dur',
        programName: 'Duration Check',
        isRepeatingSplit: true,
        weeks: [
          WeekDraft(
            id: 'w1',
            title: 'Cycle',
            days: [
              DayDraft(
                id: 'd1',
                name: 'Authored Day',
                durationMinutes: 42,
                blocks: [
                  BlockDraft(
                    id: 'b1',
                    name: 'Main',
                    exercises: [
                      ExerciseDraft(
                        id: 'e1',
                        name: 'Squat',
                        logMode: 'weightReps',
                        targetSets: 3,
                        repsLabel: '8',
                      ),
                    ],
                  ),
                ],
              ),
              DayDraft(
                id: 'd2',
                name: 'Auto Day',
                durationMinutes: null,
                blocks: [
                  BlockDraft(
                    id: 'b2',
                    name: 'Main',
                    exercises: [
                      ExerciseDraft(
                        id: 'e2',
                        name: 'Plank',
                        logMode: 'time',
                        targetSets: 2,
                        durationSeconds: 60,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      final model = draft.toProgramModel(_library);
      expect(model.weeks.single.days[0].estimatedDurationSeconds, 42 * 60);
      expect(model.weeks.single.days[1].estimatedDurationSeconds, isNull);
    });

    test('enforces all validation rules', () {
      final emptyName = TrackDraft.empty().copyWith(programName: 'A');
      expect(
        emptyName.validate(),
        contains('Track name must be 2 to 80 characters.'),
      );

      final tooLongName = TrackDraft.empty().copyWith(
        programName: List.filled(81, 'x').join(),
      );
      expect(
        tooLongName.validate(),
        contains('Track name must be 2 to 80 characters.'),
      );

      final restOnly = TrackDraft(
        programId: 'p1',
        programName: 'Valid Name',
        weeks: [
          WeekDraft(
            id: 'w1',
            title: 'W1',
            days: [DayDraft.empty(isRest: true)],
          ),
        ],
      );
      expect(
        restOnly.validate(),
        contains('Track must include at least one non-rest training day.'),
      );

      final invalidExercises = TrackDraft(
        programId: 'p2',
        programName: 'Exercise Validation',
        weeks: [
          WeekDraft(
            id: 'w1',
            title: 'W1',
            days: [
              DayDraft(
                id: 'd1',
                name: 'Day 1',
                blocks: [
                  BlockDraft(
                    id: 'b1',
                    name: 'B1',
                    exercises: [
                      const ExerciseDraft(
                        id: 'e1',
                        name: 'Bad Distance',
                        logMode: 'distance',
                        targetSets: 1,
                        distanceMeters: 0,
                      ),
                      const ExerciseDraft(
                        id: 'e2',
                        name: 'Bad Time',
                        logMode: 'time',
                        targetSets: 1,
                        durationSeconds: 0,
                      ),
                      const ExerciseDraft(
                        id: 'e3',
                        name: 'Bad Cumulative',
                        logMode: 'cumulative',
                        targetSets: 1,
                        repTarget: 0,
                      ),
                      const ExerciseDraft(
                        id: 'e4',
                        name: 'Bad Sets',
                        logMode: 'weightReps',
                        targetSets: 0,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      final errors = invalidExercises.validate();
      expect(errors.any((e) => e.contains('Bad Distance')), isTrue);
      expect(errors.any((e) => e.contains('Bad Time')), isTrue);
      expect(errors.any((e) => e.contains('Bad Cumulative')), isTrue);
      expect(errors.any((e) => e.contains('Bad Sets')), isTrue);
    });

    test('converts repeating split vs multi-week program and computes weeklySets', () {
      final squat = _library.exercises['Barbell_Squat']!;
      final bench = _library.exercises['Barbell_Bench_Press_-_Medium_Grip']!;

      final week1 = WeekDraft(
        id: 'w1',
        number: 1,
        title: 'Base',
        days: [
          DayDraft(
            id: 'd1',
            name: 'Full Body',
            blocks: [
              BlockDraft(
                id: 'b1',
                name: 'Main Lifts',
                exercises: [
                  ExerciseDraft.fromLibrary(squat, targetSets: 4),
                  ExerciseDraft.fromLibrary(bench, targetSets: 3),
                ],
              ),
            ],
          ),
        ],
      );
      final week2 = week1.duplicate(newNumber: 2);

      final repeating = TrackDraft(
        programId: 'custom-split-1',
        programName: 'My Repeating Split',
        isRepeatingSplit: true,
        weeks: [week1, week2],
      ).toProgramModel(_library);

      expect(repeating.isRepeatingSplit, isTrue);
      expect(repeating.trackKind, 'split');
      expect(repeating.category, 'split');
      expect(repeating.sourceType, 'custom');
      expect(repeating.weeks, hasLength(1));
      expect(repeating.weeklySets['quads']?.direct, 4);
      expect(repeating.weeklySets['chest']?.direct, 3);

      final multiWeek = TrackDraft(
        programId: 'custom-prog-1',
        programName: 'My 2-Week Program',
        isRepeatingSplit: false,
        weeks: [week1, week2],
      ).toProgramModel(_library);

      expect(multiWeek.isRepeatingSplit, isFalse);
      expect(multiWeek.trackKind, 'program');
      expect(multiWeek.weeks, hasLength(2));
    });
  });

  group('TrackBuilderScreen widget tests', () {
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('creates a repeating split with library + custom distance exercise, saves, and logs a workout', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? savedProgramId;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            libraryProvider.overrideWith((ref) async => _library),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      savedProgramId = await Navigator.of(context).push<String>(
                        MaterialPageRoute(
                          builder: (_) => const TrackBuilderScreen(),
                        ),
                      );
                    },
                    child: const Text('Open Builder'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('Open Builder'));
      await _settle(tester);

      // Single coral AccentButton on TrackBuilderScreen.
      final coralButtons = find
          .byType(AccentButton)
          .evaluate()
          .where((e) => (e.widget as AccentButton).onPressed != null)
          .toList();
      expect(coralButtons, hasLength(1));
      expect(
        (coralButtons.single.widget as AccentButton).label,
        'Save Track',
      );

      // Fill track name & schedule.
      await tester.enterText(
        find.byKey(const Key('trackNameField')),
        'Hybrid Track',
      );
      await tester.enterText(
        find.byKey(const Key('trackScheduleField')),
        'Mon / Thu',
      );

      // Add an exercise from the library.
      final addExerciseBtn = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('add-exercise-'),
      );
      await _scrollAndTap(tester, addExerciseBtn.first);

      await tester.enterText(
        find.byKey(const Key('pickerLibrarySearch')),
        'Barbell Squat',
      );
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('picker-lib-Barbell_Squat')));
      await _settle(tester);

      await tester.enterText(find.byKey(const Key('pickerSetsField')), '2');
      await tester.enterText(find.byKey(const Key('pickerRepsField')), '8');
      await _settle(tester);
      expect(find.text('2 × 8'), findsOneWidget);

      await _scrollAndTap(tester, find.byKey(const Key('pickerConfirmButton')));

      // Add a custom distance exercise.
      await _scrollAndTap(tester, addExerciseBtn.first);

      await tester.tap(
        find.descendant(
          of: find.byType(ExercisePickerSheet),
          matching: find.text('Custom'),
        ),
      );
      await _settle(tester);
      await tester.enterText(
        find.byKey(const Key('pickerCustomName')),
        'Tempo Run',
      );
      await tester.tap(find.byKey(const ValueKey('picker-mode-distance')));
      await _settle(tester);
      await tester.enterText(
        find.byKey(const Key('pickerDistanceField')),
        '1500',
      );
      await _settle(tester);
      expect(find.text('1.5 km'), findsOneWidget);

      await _scrollAndTap(tester, find.byKey(const Key('pickerConfirmButton')));

      // Set authored duration minutes.
      final durationField = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('day-duration-') &&
            !(w.key! as ValueKey<String>).value.startsWith(
              'day-duration-auto-',
            ),
      );
      await _scrollAndEnterText(tester, durationField.first, '45');

      // Save Track.
      await tester.tap(find.byKey(const Key('saveTrackButton')));
      await tester.runAsync(() async {
        for (var i = 0; i < 20 && savedProgramId == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await _settle(tester);

      expect(
        find.byKey(const Key('trackBuilderValidationErrors')),
        findsNothing,
      );
      expect(savedProgramId, isNotNull);
      final repo = ProgramRepository(db);
      final saved = await tester.runAsync(
        () => repo.getSavedTrackById(savedProgramId!),
      );
      expect(saved, isNotNull);
      expect(saved!.programName, 'Hybrid Track');
      expect(saved.isRepeatingSplit, isTrue);
      expect(saved.trackKind, 'split');
      expect(saved.sourceType, 'custom');
      expect(saved.weeklySets['quads']?.direct, 2);
      final day = saved.weeks.single.days.single;
      expect(day.estimatedDurationSeconds, 45 * 60);
      expect(day.blocks.single.exercises, hasLength(2));
      expect(day.blocks.single.exercises[0].libraryId, 'Barbell_Squat');
      expect(day.blocks.single.exercises[0].id, isNot('Barbell_Squat'));
      expect(day.blocks.single.exercises[1].logMode, 'distance');
      expect(day.blocks.single.exercises[1].distanceMeters, 1500);

      // Run & log a workout session from the saved custom track via DayDetailScreen.
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('day-detail-scope'),
          overrides: [
            databaseProvider.overrideWithValue(db),
            libraryProvider.overrideWith((ref) async => _library),
            currentProgramProvider.overrideWith((ref) async => saved),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: DayDetailScreen(
              programId: saved.programId,
              dayId: day.id,
            ),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('Day 1'), findsOneWidget);
      await tester.tap(find.text('Start Day 1 Workout'));
      await _settle(tester);

      // Log 2 sets of Barbell Squat + 1 distance set of Tempo Run.
      final logSetFinder = find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.data != null &&
            RegExp(r'^Log Set \d+$').hasMatch(w.data!),
      );
      for (var i = 0; i < 3; i++) {
        await tester.ensureVisible(logSetFinder.first);
        await tester.tap(logSetFinder.first);
        await _settle(tester);
      }

      await tester.tap(find.text('Finish workout'));
      await _settle(tester);

      final sessions = await tester.runAsync(
        () => db.select(db.workoutSessions).get(),
      );
      expect(sessions, hasLength(1));
      expect(sessions!.single.programId, saved.programId);
      expect(sessions.single.finishedAt, isNotNull);

      final logs = await tester.runAsync(
        () => db.select(db.exerciseLogs).get(),
      );
      expect(logs, hasLength(3));
      expect(
        logs!.where((l) => l.logMode == 'distance').single.distanceMeters,
        1500,
      );
    });

    testWidgets('creates a multi-week program with duplicated week and fresh IDs', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? savedId;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            libraryProvider.overrideWith((ref) async => _library),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      savedId = await Navigator.of(context).push<String>(
                        MaterialPageRoute(
                          builder: (_) => const TrackBuilderScreen(),
                        ),
                      );
                    },
                    child: const Text('New Track'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('New Track'));
      await _settle(tester);

      await tester.enterText(
        find.byKey(const Key('trackNameField')),
        'Two Week Strength',
      );
      await tester.tap(find.byKey(const Key('format-multi-week')));
      await _settle(tester);

      // Add one timed custom exercise in Week 1.
      final addExerciseBtn = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('add-exercise-'),
      );
      await _scrollAndTap(tester, addExerciseBtn.first);

      await tester.tap(
        find.descendant(
          of: find.byType(ExercisePickerSheet),
          matching: find.text('Custom'),
        ),
      );
      await _settle(tester);
      await tester.enterText(
        find.byKey(const Key('pickerCustomName')),
        'Dead Hang',
      );
      await tester.tap(find.byKey(const ValueKey('picker-mode-time')));
      await _settle(tester);
      await tester.enterText(
        find.byKey(const Key('pickerDurationField')),
        '40',
      );
      await _settle(tester);
      await _scrollAndTap(tester, find.byKey(const Key('pickerConfirmButton')));
      expect(find.text('Dead Hang'), findsOneWidget);

      // Duplicate Week 1 -> Week 2.
      await _scrollAndTap(tester, find.byKey(const Key('duplicateWeekButton')));
      expect(find.byKey(const ValueKey('week-chip-2')), findsOneWidget);

      await tester.tap(find.byKey(const Key('saveTrackButton')));
      await tester.runAsync(() async {
        for (var i = 0; i < 20 && savedId == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await _settle(tester);

      final errBox = find.byKey(const Key('trackBuilderValidationErrors'));
      if (errBox.evaluate().isNotEmpty) {
        final texts = find
            .descendant(of: errBox, matching: find.byType(Text))
            .evaluate()
            .map((e) => (e.widget as Text).data)
            .toList();
        fail('Unexpected validation errors: $texts');
      }
      expect(savedId, isNotNull);
      final saved = await tester.runAsync(
        () => ProgramRepository(db).getSavedTrackById(savedId!),
      );
      expect(saved, isNotNull);
      expect(saved!.isRepeatingSplit, isFalse);
      expect(saved.trackKind, 'program');
      expect(saved.weeks, hasLength(2));
      expect(saved.weeks[0].days.single.id, isNot(saved.weeks[1].days.single.id));
      expect(
        saved.weeks[0].days.single.blocks.single.exercises.single.id,
        isNot(saved.weeks[1].days.single.blocks.single.exercises.single.id),
      );
      expect(
        saved.weeks[0].days.single.blocks.single.exercises.single.prescription,
        '3 × 40s',
      );
    });

    testWidgets('clones a bundled track and respects active-workout guard on edit', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? clonedId;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            libraryProvider.overrideWith((ref) async => _library),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      clonedId = await Navigator.of(context).push<String>(
                        MaterialPageRoute(
                          builder: (_) => const TrackBuilderScreen(
                            cloneFromProgramId: 'split-gym-full-3',
                          ),
                        ),
                      );
                    },
                    child: const Text('Clone Split'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('Clone Split'));
      await tester.runAsync(() async {
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          if (find.text('Gym Full Body (Copy)').evaluate().isNotEmpty) break;
        }
      });
      await _settle(tester);

      expect(find.text('Gym Full Body (Copy)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('saveTrackButton')));
      await _settle(tester);

      expect(clonedId, isNotNull);
      final cloned = await tester.runAsync(
        () => ProgramRepository(db).getSavedTrackById(clonedId!),
      );
      expect(cloned, isNotNull);
      expect(cloned!.sourceTrackId, 'split-gym-full-3');
      expect(cloned.sourceType, 'custom');

      // Open editor for clonedId while an active workout is running on clonedId.
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          libraryProvider.overrideWith((ref) async => _library),
        ],
      );
      addTearDown(container.dispose);
      container.read(activeWorkoutSessionProvider.notifier).start(
            programId: cloned.programId,
            dayId: cloned.weeks.first.days.first.id,
            dayName: cloned.weeks.first.days.first.name,
            startTime: DateTime.now(),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: TrackBuilderScreen(programId: cloned.programId),
          ),
        ),
      );
      await _settle(tester);

      expect(
        find.byKey(const Key('activeWorkoutGuardNotice')),
        findsOneWidget,
      );
      final saveButton = tester.widget<AccentButton>(
        find.byKey(const Key('saveTrackButton')),
      );
      expect(saveButton.onPressed, isNull);
    });
  });
}
