import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';
import 'package:drift/native.dart';
import 'package:fitness_tracker/app.dart';
import 'package:fitness_tracker/core/widgets/day_app_bar.dart';
import 'package:fitness_tracker/main.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/features/home/home_providers.dart';

void main() {
  test('daily motivation quote is stable for the same date', () {
    final first = dailyMotivationQuote(DateTime(2026, 9, 16));
    final second = dailyMotivationQuote(DateTime(2026, 9, 16, 23, 59));

    expect(first.quote, second.quote);
    expect(first.source, isNotEmpty);
  });

  testWidgets('HomeScreen renders action tiles and analytics', (
    WidgetTester tester,
  ) async {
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
    expect(find.byIcon(LucideIcons600.play), findsOneWidget);
    expect(find.text('Start workout'), findsOneWidget);
    expect(find.text('This week'), findsNothing);
    expect(find.text('Training volume', skipOffstage: false), findsNothing);
    expect(find.text('Consistency', skipOffstage: false), findsOneWidget);
    expect(find.text('Personal records', skipOffstage: false), findsOneWidget);
    expect(find.text('Next milestone', skipOffstage: false), findsOneWidget);
    expect(
      find.byIcon(LucideIcons600.quote, skipOffstage: false),
      findsOneWidget,
    );

    // Quote card sits directly below Today's session and above Streak KPI.
    final startRect = tester.getRect(find.text('Start workout'));
    final quoteRect = tester.getRect(find.byIcon(LucideIcons600.quote));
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
}
