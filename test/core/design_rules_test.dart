import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fitness_tracker/app.dart';
import 'package:fitness_tracker/core/theme/app_colors.dart';
import 'package:fitness_tracker/core/theme/app_theme.dart';
import 'package:fitness_tracker/core/widgets/accent.dart';
import 'package:fitness_tracker/core/widgets/app_card.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/crew_model.dart';
import 'package:fitness_tracker/data/models/library_model.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/data/repositories/program_repository.dart';
import 'package:fitness_tracker/features/catalog/catalog_providers.dart';
import 'package:fitness_tracker/features/catalog/catalog_screen.dart';
import 'package:fitness_tracker/features/catalog/catalog_track_detail_screen.dart';
import 'package:fitness_tracker/features/crew/crew_screen.dart';
import 'package:fitness_tracker/features/explore/explore_providers.dart';
import 'package:fitness_tracker/features/home/home_providers.dart';
import 'package:fitness_tracker/features/program/builder/track_builder_screen.dart';
import 'package:fitness_tracker/features/program/program_providers.dart';
import 'package:fitness_tracker/features/tokens/milestone_vault_screen.dart';
import 'package:fitness_tracker/main.dart';
import 'package:fitness_tracker/router.dart';
import 'package:fitness_tracker/services/connectivity_monitor.dart';
import 'package:fitness_tracker/services/crew_service.dart';
import 'package:fitness_tracker/services/marketplace_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Enforces design/DESIGN.md › Coral accent across every screen:
/// at most one coral main action per screen, and coral in the places the
/// adoption table (§9) says it belongs.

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
  await tester.pump(const Duration(milliseconds: 300));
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

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await _settle(tester);
}

/// Enabled coral main-action buttons on screen right now.
List<AccentButton> _mainActions() => find
    .byType(AccentButton)
    .evaluate()
    .map((e) => e.widget as AccentButton)
    .where((b) => b.onPressed != null)
    .toList();

void _atMostOne(String screen) {
  final actions = _mainActions();
  expect(
    actions.length,
    lessThanOrEqualTo(1),
    reason:
        '$screen shows ${actions.length} coral main actions '
        '(${actions.map((a) => a.label).join(', ')}); DESIGN.md allows one',
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appRouter.go('/');
  });

  testWidgets('every screen has at most one coral main action, in place', (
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
          initialProgramIdProvider.overrideWithValue(
            ProgramRepository.defaultProgramId,
          ),
          libraryProvider.overrideWith((ref) async => _library),
          availableProgramsProvider.overrideWith(
            (ref) async => [
              for (final id in ProgramRepository.bundledProgramAssets.keys)
                _program(id),
            ],
          ),
          currentProgramProvider.overrideWith((ref) async {
            final id = ref.watch(selectedProgramIdProvider);
            return id == null ? null : _program(id);
          }),
        ],
        child: const FitnessTrackerApp(),
      ),
    );
    await _settle(tester);
    final colors = Theme.of(tester.element(find.byType(NavigationBar)))
        .extension<AppColors>()!;

    // Home: Start workout is the main action.
    _atMostOne('Home');
    expect(_mainActions().single.label, 'Start workout');

    // Programs: the next day offers the coral Start; the selected track is a
    // coral chip; the next day's card has a coral border.
    await _tab(tester, 'Programs');
    _atMostOne('Programs');
    expect(_mainActions().single.label, 'Start');
    final selectedChips = find
        .byType(AccentChip)
        .evaluate()
        .where((e) => (e.widget as AccentChip).selected);
    expect(selectedChips, hasLength(1));
    final nextDay = tester.widget<AppCard>(
      find.ancestor(of: find.text('Start'), matching: find.byType(AppCard)),
    );
    expect(nextDay.borderColor, colors.accent);

    // Day preview: Start <day> Workout. Live: Finish workout, with a coral
    // progress bar.
    // Open the next day's card by its order disc, not the Start pill.
    final nextDayCard = find.ancestor(
      of: find.text('Start'),
      matching: find.byType(AppCard),
    );
    await tester.tap(
      find.descendant(of: nextDayCard, matching: find.byType(Text)).first,
    );
    await _settle(tester);
    _atMostOne('Day preview');
    expect(_mainActions().single.label, startsWith('Start '));
    await tester.tap(find.text(_mainActions().single.label));
    await _settle(tester);
    _atMostOne('Live workout');
    expect(_mainActions().single.label, 'Finish workout');
    final progress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator).first,
    );
    expect(progress.color, colors.accent);
    await tester.tap(find.text('Finish workout'));
    await _settle(tester);

    // Explore: muscle library only (no Splits tab) and 0 coral main actions.
    await _tab(tester, 'Explore');
    _atMostOne('Explore muscles');
    expect(_mainActions(), isEmpty);
    expect(find.text('Splits'), findsNothing);

    // Progress and Nutrition: never more than one.
    await _tab(tester, 'Progress');
    _atMostOne('Progress');
    await _tab(tester, 'Nutrition');
    _atMostOne('Nutrition');
    final camera = tester.widget<AppCard>(
      find.ancestor(of: find.text('Snap Meal'), matching: find.byType(AppCard)),
    );
    expect(camera.gradient, accentGradient(colors));
  });

  testWidgets('a disabled main action is a quiet outline, not coral', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.dark]),
        home: const Scaffold(
          body: AccentButton(label: 'Current split', onPressed: null),
        ),
      ),
    );
    final box = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byType(AccentButton),
        matching: find.byType(AnimatedContainer),
      ),
    );
    final decoration = box.decoration! as BoxDecoration;
    expect(decoration.gradient, isNull);
    expect(decoration.boxShadow, isNull);
    expect(decoration.border, isNotNull);
  });

  testWidgets('a selected chip is solid ink, never coral, and has no glow', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: Scaffold(
          body: AccentChip(label: 'Shoulders', selected: true, onTap: () {}),
        ),
      ),
    );
    final box = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byType(AccentChip),
        matching: find.byType(AnimatedContainer),
      ),
    );
    final decoration = box.decoration! as BoxDecoration;
    expect(decoration.color, AppColors.light.primary);
    expect(decoration.gradient, isNull);
    expect(decoration.boxShadow, isNull);
  });

  testWidgets('Crew screen obeys coral main-action budget in empty and active states', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final crewService = InMemoryCrewService(initialUserId: 'user-me');
    final connectivity = FakeConnectivityMonitor(initialOnline: true);
    addTearDown(connectivity.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          crewServiceProvider.overrideWithValue(crewService),
          connectivityMonitorProvider.overrideWithValue(connectivity),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: const [AppColors.light]),
          home: const CrewScreen(),
        ),
      ),
    );
    await _settle(tester);

    // Empty state: single coral main action ("Create a group").
    _atMostOne('Crew empty');
    expect(_mainActions().single.label, 'Create a group');

    // Active state: 0 coral main actions and solid-ink selected group chip.
    await crewService.createGroup(name: 'Morning Crew', displayName: 'Alex');
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('crew-active-scope'),
        overrides: [
          databaseProvider.overrideWithValue(db),
          crewServiceProvider.overrideWithValue(crewService),
          connectivityMonitorProvider.overrideWithValue(connectivity),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: const [AppColors.light]),
          home: const CrewScreen(),
        ),
      ),
    );
    await _settle(tester);

    expect(_mainActions(), isEmpty);
    final selectedChips = find
        .byType(AccentChip)
        .evaluate()
        .where((e) => (e.widget as AccentChip).selected);
    expect(selectedChips, hasLength(1));
  });

  testWidgets('/tokens (MilestoneVaultScreen) obeys coral main-action budget before and after TokenDetailSheet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    appRouter.go('/tokens');
    addTearDown(() => appRouter.go('/'));

    // Empty vault: disabled AccentButton renders quietly, 0 enabled coral actions.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const FitnessTrackerApp(),
      ),
    );
    await _settle(tester);

    expect(find.byType(MilestoneVaultScreen), findsOneWidget);
    _atMostOne('/tokens empty');
    expect(_mainActions(), isEmpty);

    // Populate 5 completed sessions and refresh providers -> single enabled coral
    // main action ("Share latest token").
    for (var i = 1; i <= 5; i++) {
      final start = DateTime(2026, 10, i, 8, 0, 0);
      await db.into(db.workoutSessions).insert(
        WorkoutSessionsCompanion.insert(
          programId: 'split-gym-ul-4',
          weekId: 'w1',
          dayId: 'd1',
          dayName: 'Upper $i',
          startedAt: Value(start),
          finishedAt: Value(start.add(const Duration(minutes: 45))),
        ),
      );
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MilestoneVaultScreen)),
    );
    container.invalidate(dashboardAnalyticsProvider);
    container.invalidate(milestoneCollectionProvider);
    await _settle(tester);

    _atMostOne('/tokens populated');
    expect(_mainActions().single.label, 'Share latest token');

    // Open TokenDetailSheet: underlying screen keeps 1 coral action, sheet adds 0.
    await tester.tap(find.text('5 workouts'));
    await _settle(tester);

    expect(find.byType(TokenDetailSheet), findsOneWidget);
    _atMostOne('/tokens with TokenDetailSheet');
    expect(_mainActions().single.label, 'Share latest token');
    expect(
      find.descendant(
        of: find.byType(TokenDetailSheet),
        matching: find.byType(AccentButton),
      ),
      findsNothing,
    );
  });

  testWidgets('active Crew screen with milestone tokens and unlock badge still has 0 coral main actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final crewService = InMemoryCrewService(initialUserId: 'user-me');
    final connectivity = FakeConnectivityMonitor(initialOnline: true);
    addTearDown(connectivity.dispose);

    final group = await crewService.createGroup(
      name: 'Foundry Crew',
      displayName: 'Alex',
    );
    crewService.switchActiveUser('user-sam');
    await crewService.joinGroup(
      inviteCode: group.inviteCode,
      displayName: 'Sam',
    );
    crewService.seedMemberMilestones(
      groupId: group.id,
      userId: 'user-sam',
      totalWorkouts: 25,
    );
    await crewService.publishActivity(
      groupId: group.id,
      displayName: 'Sam',
      payload: WorkoutActivityPayload(
        localSessionId: 25,
        programName: 'Gym Upper / Lower',
        dayName: 'Lower B',
        workoutKind: CrewWorkoutKind.strength,
        durationMinutes: 45,
        totalSets: 12,
        totalVolumeKg: 3600,
        distanceMeters: 0,
        streakDays: 4,
        finishedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        totalWorkouts: 25,
        earnedMilestones: const [1, 5, 10, 25],
        unlockedMilestone: 25,
      ),
    );
    crewService.switchActiveUser('user-me');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          crewServiceProvider.overrideWithValue(crewService),
          connectivityMonitorProvider.overrideWithValue(connectivity),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const CrewScreen(),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Unlocked · 25 Quarter-Century'), findsOneWidget);
    expect(_mainActions(), isEmpty);
  });

  testWidgets('empty Home and Programs obey coral main-action budget', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 2000);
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
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await _settle(tester);

    _atMostOne('Home empty');
    expect(_mainActions().single.label, 'Choose a track');

    await _tab(tester, 'Programs');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await _settle(tester);

    _atMostOne('Programs empty');
    expect(_mainActions().single.label, 'Browse Workouts & Splits');
    expect(find.byType(OutlinedButton), findsOneWidget);
  });

  testWidgets(
    'CatalogScreen, CatalogTrackDetailScreen, and TrackBuilderScreen obey coral main-action budget',
    (tester) async {
      tester.view.physicalSize = const Size(430, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final marketplace = InMemoryMarketplaceService(initialUserId: 'author-1');
      final split = _program('split-gym-ul-4');
      final published = await marketplace.publishTrack(
        authorDisplayName: 'Alex',
        title: 'Community Upper / Lower',
        description: 'Four day hypertrophy split',
        trackKind: 'split',
        isRepeatingSplit: true,
        setting: 'gym',
        level: 'Intermediate',
        daysPerWeek: 4,
        durationWeeks: 1,
        tags: const ['hypertrophy'],
        payloadJson: split.toJson(),
        exerciseCount: 8,
      );
      marketplace.switchActiveUser('user-viewer');

      final bundledTracks = [
        for (final id in ProgramRepository.bundledProgramAssets.keys)
          _program(id),
        for (final id in ProgramRepository.bundledSplitAssets.keys)
          _program(id),
      ];

      appRouter.go('/catalog');
      addTearDown(() => appRouter.go('/'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            libraryProvider.overrideWith((ref) async => _library),
            marketplaceServiceProvider.overrideWithValue(marketplace),
            bundledCatalogTracksProvider.overrideWith(
              (ref) async => bundledTracks,
            ),
          ],
          child: const FitnessTrackerApp(),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await _settle(tester);

      // Catalog Prebuilt: 0 coral AccentButtons.
      expect(find.byType(CatalogScreen), findsOneWidget);
      _atMostOne('Catalog Prebuilt');
      expect(_mainActions(), isEmpty);

      // Catalog Community: 0 coral AccentButtons.
      await tester.tap(find.text('Community'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await _settle(tester);
      _atMostOne('Catalog Community');
      expect(_mainActions(), isEmpty);

      // CatalogTrackDetail (Prebuilt): <= 1 coral AccentButton ("Use this track").
      await tester.tap(find.text('Prebuilt'));
      await _settle(tester);
      await tester.tap(
        find.byKey(const ValueKey('catalog-prebuilt-split-gym-ul-4')),
      );
      await _settle(tester);
      await _pumpUntilFound(
        tester,
        find.byKey(const Key('catalog-primary-action')),
      );
      await _settle(tester);

      expect(find.byType(CatalogTrackDetailScreen), findsOneWidget);
      _atMostOne('CatalogTrackDetail prebuilt');
      expect(_mainActions().single.label, 'Use this track');

      // CatalogTrackDetail (Community): <= 1 coral AccentButton ("Import & Use").
      appRouter.go('/catalog/community/${published.track.id}');
      await _settle(tester);
      await _pumpUntilFound(
        tester,
        find.byKey(const Key('catalog-primary-action')),
      );
      await _settle(tester);

      expect(find.byType(CatalogTrackDetailScreen), findsOneWidget);
      _atMostOne('CatalogTrackDetail community');
      expect(_mainActions().single.label, 'Import & Use');

      // TrackBuilderScreen: 1 coral AccentButton ("Save Track").
      appRouter.go('/track-builder');
      await _settle(tester);
      await _pumpUntilFound(tester, find.byKey(const Key('saveTrackButton')));
      await _settle(tester);

      expect(find.byType(TrackBuilderScreen), findsOneWidget);
      _atMostOne('TrackBuilder');
      expect(_mainActions().single.label, 'Save Track');
    },
  );
}
