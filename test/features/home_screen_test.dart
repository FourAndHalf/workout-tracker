import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fitness_tracker/app.dart';
import 'package:fitness_tracker/core/widgets/day_app_bar.dart';
import 'package:fitness_tracker/core/widgets/plate_token.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/features/home/home_providers.dart';
import 'package:fitness_tracker/features/program/program_providers.dart';
import 'package:fitness_tracker/features/tokens/milestone_vault_screen.dart';
import 'package:fitness_tracker/main.dart';
import 'package:fitness_tracker/router.dart';
import 'package:fitness_tracker/features/home/widgets/quote_card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('daily motivation quote is stable for the same date', () {
    final first = dailyMotivationQuote(DateTime(2026, 9, 16));
    final second = dailyMotivationQuote(DateTime(2026, 9, 16, 23, 59));

    expect(first.quote, second.quote);
    expect(first.source, isNotEmpty);
  });

  testWidgets('HomeScreen renders empty-track state and analytics on fresh install', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    appRouter.go('/');
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const FitnessTrackerApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final now = DateTime.now();
    expect(find.text(greetingFor(now)), findsOneWidget);
    expect(
      find.text('${weekdayLabel(now)}, ${shortDateLabel(now)}'),
      findsOneWidget,
    );
    expect(find.byIcon(LucideIcons600.music), findsOneWidget);
    expect(find.byIcon(LucideIcons600.settings), findsOneWidget);
    expect(find.byIcon(LucideIcons600.users), findsOneWidget);
    expect(find.text('GET STARTED'), findsOneWidget);
    expect(find.text('No track selected'), findsOneWidget);
    expect(find.text('Choose a track'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-create-track')), findsOneWidget);
    expect(find.text('Start workout'), findsNothing);
    expect(find.text('This week'), findsNothing);
    expect(find.text('Training volume', skipOffstage: false), findsNothing);
    expect(find.text('Consistency', skipOffstage: false), findsOneWidget);
    expect(find.text('Personal records', skipOffstage: false), findsOneWidget);
    expect(find.text('Next milestone', skipOffstage: false), findsOneWidget);
    expect(
      find.byType(QuoteCard, skipOffstage: false),
      findsOneWidget,
    );

    // Quote card sits directly below Choose a track and above Streak KPI.
    final chooseRect = tester.getRect(find.text('Choose a track'));
    final quoteRect = tester.getRect(find.byType(QuoteCard));
    final streakRect = tester.getRect(find.text('Streak'));
    expect(quoteRect.top, greaterThan(chooseRect.bottom));
    expect(streakRect.top, greaterThan(quoteRect.bottom));
  });

  testWidgets('HomeScreen renders active-track session card when track selected', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    appRouter.go('/');
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    final activeProgram = ProgramModel(
      schemaVersion: 1,
      programId: 'custom-active',
      programName: 'Custom Strength',
      weeks: [
        WeekModel(
          number: 1,
          id: 'w1',
          title: 'Week 1',
          days: [
            DayModel(
              id: 'd1',
              name: 'Push Day',
              order: 1,
              blocks: [
                BlockModel(
                  id: 'b1',
                  name: 'Bench',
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
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          currentProgramProvider.overrideWith((ref) async => activeProgram),
        ],
        child: const FitnessTrackerApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("TODAY'S SESSION"), findsOneWidget);
    expect(find.text('Push Day'), findsOneWidget);
    expect(find.byIcon(LucideIcons600.play), findsOneWidget);
    expect(find.text('Start workout'), findsOneWidget);
    expect(find.text('No track selected'), findsNothing);

    final startRect = tester.getRect(find.text('Start workout'));
    final quoteRect = tester.getRect(find.byType(QuoteCard));
    final streakRect = tester.getRect(find.text('Streak'));
    expect(quoteRect.top, greaterThan(startRect.bottom));
    expect(streakRect.top, greaterThan(quoteRect.bottom));
  });

  testWidgets('every KPI sits whole on a phone-width screen', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => db.close());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const FitnessTrackerApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    for (final label in ['Streak', 'Sessions']) {
      final rect = tester.getRect(find.text(label));
      expect(rect.left, greaterThanOrEqualTo(0), reason: label);
      expect(rect.right, lessThanOrEqualTo(390), reason: label);
    }
    expect(find.text('Volume'), findsNothing);
    expect(find.text('Sets'), findsNothing);
  });

  test('greetingFor follows the time of day', () {
    expect(greetingFor(DateTime(2026, 10, 20, 7)), 'Good morning');
    expect(greetingFor(DateTime(2026, 10, 20, 13)), 'Good afternoon');
    expect(greetingFor(DateTime(2026, 10, 20, 21)), 'Good evening');
  });

  test('DashboardAnalytics calculates weekly metrics from persisted data', () {
    final analytics = DashboardAnalytics.fromData(
      sessions: [
        WorkoutSession(
          id: 1,
          programId: 'p',
          weekId: 'w',
          dayId: 'd',
          dayName: 'Arms',
          startedAt: DateTime(2026, 9, 16),
          finishedAt: DateTime(2026, 9, 16, 1),
          notes: null,
        ),
      ],
      logs: [
        ExerciseLog(
          id: 1,
          sessionId: 1,
          blockId: 'b',
          exerciseId: 'e',
          exerciseName: 'Bench Press',
          blockType: 'straight',
          logMode: 'weightReps',
          setNumber: 1,
          weight: 50,
          reps: 10,
          targetReps: 10,
          hitFailure: false,
          durationSeconds: null,
          notes: null,
          loggedAt: DateTime(2026, 9, 16),
        ),
      ],
      now: DateTime(2026, 9, 16),
    );

    expect(analytics.workoutsThisWeek, 1);
    expect(analytics.setsThisWeek, 1);
    expect(analytics.volumeThisWeek, 500);
    expect(analytics.currentStreak, 1);
    expect(analytics.topExerciseName, 'Bench Press');
    expect(analytics.topExerciseWeight, 50);
  });

  testWidgets('Home milestone module renders earned plates and opens /tokens vault', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    appRouter.go('/');
    addTearDown(() => appRouter.go('/'));

    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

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

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const FitnessTrackerApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Next milestone'), findsOneWidget);
    expect(find.text('10 workouts'), findsOneWidget);
    expect(find.text('Vault (2) ›'), findsOneWidget);
    expect(find.text('Earned tokens'), findsOneWidget);
    expect(find.byType(PlateTokenGraphic), findsNWidgets(2));

    await tester.ensureVisible(find.text('Next milestone'));
    await tester.tap(find.text('Next milestone'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(MilestoneVaultScreen), findsOneWidget);
    expect(find.text('Milestone Vault'), findsOneWidget);
    expect(find.text('Change Plate'), findsAtLeast(1));
  });
}
