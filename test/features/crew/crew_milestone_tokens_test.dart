import 'package:drift/native.dart';
import 'package:fitness_tracker/core/theme/app_theme.dart';
import 'package:fitness_tracker/core/widgets/plate_token.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/crew_model.dart';
import 'package:fitness_tracker/features/crew/crew_screen.dart';
import 'package:fitness_tracker/main.dart';
import 'package:fitness_tracker/services/connectivity_monitor.dart';
import 'package:fitness_tracker/services/crew_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late InMemoryCrewService crewService;
  late FakeConnectivityMonitor connectivity;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    crewService = InMemoryCrewService(initialUserId: 'user-me');
    connectivity = FakeConnectivityMonitor(initialOnline: true);
  });

  tearDown(() async {
    connectivity.dispose();
    await db.close();
  });

  Widget buildApp({ThemeData? theme}) => ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      crewServiceProvider.overrideWithValue(crewService),
      connectivityMonitorProvider.overrideWithValue(connectivity),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      home: const CrewScreen(),
    ),
  );

  testWidgets('renders member PlateTokenPill, opens member tokens sheet, and shows activity unlock badge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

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
        durationMinutes: 50,
        totalSets: 14,
        totalVolumeKg: 4200,
        distanceMeters: 0,
        streakDays: 6,
        finishedAt: DateTime.now().subtract(const Duration(minutes: 10)),
        totalWorkouts: 25,
        earnedMilestones: const [1, 5, 10, 25],
        unlockedMilestone: 25,
      ),
    );
    crewService.switchActiveUser('user-me');

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Weekly consistency card shows Sam's 25 PlateTokenPill.
    final samPill = find.descendant(
      of: find.byKey(const ValueKey('crew-member-row-user-sam')),
      matching: find.byType(PlateTokenPill),
    );
    expect(samPill, findsOneWidget);
    expect(
      find.descendant(of: samPill, matching: find.text('25')),
      findsOneWidget,
    );

    // Activity card renders the milestone unlock badge.
    expect(find.text('Unlocked · 25 Quarter-Century'), findsOneWidget);

    // Tapping Sam's row opens _MemberTokensSheet listing [1, 5, 10, 25].
    await tester.tap(find.byKey(const ValueKey('crew-member-row-user-sam')));
    await tester.pumpAndSettle();

    expect(find.text('25 workouts · 4 foundry plates'), findsOneWidget);
    expect(find.text('Quarter-Century'), findsOneWidget);
    expect(find.text('Ten Plate'), findsOneWidget);
    expect(find.text('Change Plate'), findsOneWidget);
    expect(find.text('Collar Pin'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ignores invalid remote milestone integers safely across models and CrewScreen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Remote JSON with unrecognized/invalid milestone values must sanitize cleanly.
    final decodedMember = CrewMember.fromJson({
      'group_id': 'g-1',
      'user_id': 'user-remote',
      'display_name': 'Remote Athlete',
      'role': 'member',
      'joined_at': DateTime.utc(2026, 10, 1).toIso8601String(),
      'total_workouts': 6,
      'earned_milestones': [-3, 0, 1, 7, 42, 999],
    });
    expect(decodedMember.effectiveMilestones, [1]);
    expect(decodedMember.highestMilestone, 1);

    final decodedActivity = CrewActivity.fromJson({
      'id': 'act-invalid',
      'group_id': 'g-1',
      'user_id': 'user-remote',
      'local_session_id': 9,
      'display_name': 'Remote Athlete',
      'program_name': 'Strength',
      'day_name': 'Push Day',
      'workout_kind': 'strength',
      'duration_minutes': 40,
      'total_sets': 10,
      'total_volume_kg': 2500,
      'distance_meters': 0,
      'streak_days': 2,
      'finished_at': DateTime.utc(2026, 10, 10).toIso8601String(),
      'total_workouts': 6,
      'earned_milestones': [1, 42, 999],
      'unlocked_milestone': 42,
    });
    expect(decodedActivity.earnedMilestones, [1]);
    expect(decodedActivity.unlockedMilestone, isNull);

    // Also render CrewScreen in dark mode when payload carries invalid milestones.
    final group = await crewService.createGroup(
      name: 'Resilient Crew',
      displayName: 'Alex',
    );
    crewService.switchActiveUser('user-maya');
    await crewService.joinGroup(
      inviteCode: group.inviteCode,
      displayName: 'Maya',
    );
    await crewService.publishActivity(
      groupId: group.id,
      displayName: 'Maya',
      payload: WorkoutActivityPayload(
        localSessionId: 3,
        programName: 'Daily Mobility',
        dayName: 'Shoulder Flow',
        workoutKind: CrewWorkoutKind.mobility,
        durationMinutes: 18,
        totalSets: 4,
        totalVolumeKg: 0,
        distanceMeters: 0,
        streakDays: 1,
        finishedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        totalWorkouts: 0,
        earnedMilestones: const [42, 999],
        unlockedMilestone: 42,
      ),
    );
    crewService.switchActiveUser('user-me');

    await tester.pumpWidget(buildApp(theme: AppTheme.darkTheme));
    await tester.pumpAndSettle();

    expect(find.text('Shoulder Flow'), findsOneWidget);
    expect(find.textContaining('Unlocked ·'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders 1000-workout PlateTokenPill and unlock badge on narrow 320px and 360px viewports without overflow', (
    tester,
  ) async {
    final group = await crewService.createGroup(
      name: 'Foundry Heavy Crew',
      displayName: 'Alex',
    );
    crewService.switchActiveUser('user-veteran');
    await crewService.joinGroup(
      inviteCode: group.inviteCode,
      displayName: 'Bartholomew Longname',
    );
    crewService.seedMemberMilestones(
      groupId: group.id,
      userId: 'user-veteran',
      totalWorkouts: 1000,
    );
    await crewService.publishActivity(
      groupId: group.id,
      displayName: 'Bartholomew Longname',
      payload: WorkoutActivityPayload(
        localSessionId: 1000,
        programName: 'Gym Upper / Lower',
        dayName: 'Heavy Pull',
        workoutKind: CrewWorkoutKind.strength,
        durationMinutes: 60,
        totalSets: 18,
        totalVolumeKg: 9500,
        distanceMeters: 0,
        streakDays: 14,
        finishedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        totalWorkouts: 1000,
        earnedMilestones: const [1, 5, 10, 25, 50, 75, 100, 1000],
        unlockedMilestone: 1000,
      ),
    );
    crewService.switchActiveUser('user-me');

    for (final width in [320.0, 360.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.text('1000'), findsAtLeast(1));
      expect(find.text('Unlocked · 1000 Master Plate · 1000'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('crew-member-row-user-veteran')));
      await tester.pumpAndSettle();

      expect(find.text('Master Plate · 1000'), findsOneWidget);
      expect(tester.takeException(), isNull);

      Navigator.of(tester.element(find.text('Master Plate · 1000'))).pop();
      await tester.pumpAndSettle();
    }
  });
}
