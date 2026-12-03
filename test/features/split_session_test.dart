import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fitness_tracker/app.dart';
import 'package:fitness_tracker/core/widgets/app_card.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/library_model.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/data/repositories/program_repository.dart';
import 'package:fitness_tracker/features/explore/explore_providers.dart';
import 'package:fitness_tracker/main.dart';
import 'package:fitness_tracker/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// End to end: start from empty Home, pick a split in Catalog, enroll it,
/// start it from Programs, log every set of the first day (straight sets, a
/// superset and a timed plank), finish, and see the next day and history update.

final _library = LibraryModel.fromJson(
  jsonDecode(File('assets/library/library.json').readAsStringSync())
      as Map<String, dynamic>,
);

ProgramModel _program(String id) {
  final path =
      ProgramRepository.bundledProgramAssets[id] ??
      ProgramRepository.bundledSplitAssets[id] ??
      ProgramRepository.bundledProgramAssets[ProgramRepository
          .defaultProgramId]!;
  return ProgramModel.fromJson(
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>,
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 40; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    });
    await tester.pump();
  }
}

Future<void> _tapNav(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await _settle(tester);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appRouter.go('/');
  });

  testWidgets('a split can be enrolled via Catalog and a full session logged', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          libraryProvider.overrideWith((ref) async => _library),
        ],
        child: const FitnessTrackerApp(),
      ),
    );
    await _settle(tester);

    // 1. Fresh install starts on Home with no track selected -> open Catalog.
    await _pumpUntilFound(
      tester,
      find.byKey(const ValueKey('home-choose-track')),
    );
    expect(find.text('No track selected'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-choose-track')));
    await _settle(tester);

    // 2. Catalog -> Prebuilt -> Gym Full Body -> Use this track.
    final splitCard = find.byKey(const ValueKey('catalog-prebuilt-split-gym-full-3'));
    await _pumpUntilFound(tester, splitCard);
    await tester.ensureVisible(splitCard);
    await tester.tap(splitCard);
    await _settle(tester);

    final primaryAction = find.byKey(const Key('catalog-primary-action'));
    await _pumpUntilFound(tester, primaryAction);
    expect(find.text('Use this track'), findsOneWidget);
    await tester.tap(primaryAction);
    await _settle(tester);

    // 3. Programs shows the split's first day as the one to start.
    await _pumpUntilFound(tester, find.text('Week 1 of 4'));
    expect(find.text('0/3 done'), findsOneWidget);
    final dayA = find.widgetWithText(AppCard, 'Full Body A');
    expect(find.descendant(of: dayA, matching: find.text('Start')), findsOne);
    await tester.tap(find.descendant(of: dayA, matching: find.text('Start')));
    await _settle(tester);
    expect(find.text('Finish workout'), findsOneWidget);

    // 4. Log every set: reps-based sets by their button, the plank by its
    //    countdown. The superset's two exercises each log on their own tile.
    final day = _program('split-gym-full-3').weeks.first.days.first;
    final expectedSets = day.blocks
        .expand((b) => b.exercises)
        .fold<int>(0, (sum, e) => sum + e.targetSets);
    final logButton = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.data != null &&
          RegExp(r'^Log Set \d+$').hasMatch(w.data!),
    );
    var guard = 0;
    while (logButton.evaluate().isNotEmpty && guard++ < 60) {
      await tester.ensureVisible(logButton.first);
      await tester.tap(logButton.first);
      await _settle(tester);
    }
    var holds = 0;
    while (find.text('Start').evaluate().isNotEmpty && holds < 10) {
      await tester.ensureVisible(find.text('Start').first);
      await tester.tap(find.text('Start').first);
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.text('Log early').first);
      await _settle(tester);
      holds++;
    }
    expect(holds, 3, reason: 'the plank is 3 timed sets');
    expect(logButton, findsNothing, reason: 'every set has been logged');
    expect(find.text('$expectedSets of $expectedSets sets'), findsOneWidget);

    await tester.tap(find.text('Finish workout'));
    await _settle(tester);

    // 5. The session (with track snapshot) and every set are stored against the split.
    final sessions = await tester.runAsync(
      () => db.select(db.workoutSessions).get(),
    );
    expect(sessions, hasLength(1));
    final session = sessions!.single;
    expect(session.programId, 'split-gym-full-3');
    expect(session.programName, 'Gym Full Body');
    expect(session.trackVersion, 1);
    expect(session.daySnapshotJson, isNotNull);
    expect(session.dayId, day.id);
    expect(session.finishedAt, isNotNull);
    final logs = await tester.runAsync(() => db.select(db.exerciseLogs).get());
    expect(logs, hasLength(expectedSets));
    final plank = logs!.where((l) => l.logMode == 'time').toList();
    expect(plank, hasLength(3));
    expect(plank.every((l) => l.durationSeconds == 3), isTrue);
    expect(
      logs.where((l) => l.blockType == 'superset').map((l) => l.exerciseName),
      containsAll([
        _library.exercises['Triceps_Pushdown_-_Rope_Attachment']!.name,
        _library.exercises['Barbell_Curl']!.name,
      ]),
    );
    expect(
      logs
          .where((l) => l.logMode == 'weightReps')
          .every((l) => l.weight != null),
      isTrue,
    );

    // 6. Programs moves on to day B; day A is done.
    await _tapNav(tester, 'Programs');
    expect(find.text('1/3 done'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(AppCard, 'Full Body B'),
        matching: find.text('Start'),
      ),
      findsOne,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(AppCard, 'Full Body A'),
        matching: find.text('Done'),
      ),
      findsOne,
    );

    // 7. History lists the session and its track name.
    await _tapNav(tester, 'Progress');
    await tester.tap(find.text('History'));
    await _settle(tester);
    expect(find.text('Full Body A'), findsWidgets);
    expect(find.textContaining('Gym Full Body'), findsWidgets);

    // 8. Deleting the track leaves historical sessions & SessionDetail intact.
    await tester.runAsync(
      () => ProgramRepository(db).deleteSavedTrack('split-gym-full-3'),
    );
    await tester.ensureVisible(find.text('Full Body A').last);
    await tester.tap(find.text('Full Body A').last);
    await _settle(tester);
    expect(find.textContaining('Gym Full Body'), findsWidgets);
    expect(find.text('Full Body A'), findsOneWidget);
  });
}
