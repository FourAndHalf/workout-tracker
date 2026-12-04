import 'package:drift/native.dart';
import 'package:fitness_tracker/core/theme/app_theme.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/crew_model.dart';
import 'package:fitness_tracker/data/repositories/crew_cache_repository.dart';
import 'package:fitness_tracker/data/repositories/workout_repository.dart';
import 'package:fitness_tracker/features/crew/crew_screen.dart';
import 'package:fitness_tracker/main.dart';
import 'package:fitness_tracker/services/connectivity_monitor.dart';
import 'package:fitness_tracker/services/crew_service.dart';
import 'package:fitness_tracker/services/crew_sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FailingAuthCrewService extends InMemoryCrewService {
  _FailingAuthCrewService({super.initialUserId});

  @override
  Future<String> ensureSignedIn() =>
      Future.error(const AuthException('Anonymous sign-ins are disabled'));
}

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

  Future<String> seedFourFriendCrew() async {
    final gymGroup = await crewService.createGroup(
      name: 'Morning Lifters',
      displayName: 'Alex',
    );
    await crewService.createGroup(
      name: 'Weekend Runners',
      displayName: 'Alex',
    );

    crewService.switchActiveUser('user-sam');
    await crewService.joinGroup(
      inviteCode: gymGroup.inviteCode,
      displayName: 'Sam',
    );
    await crewService.publishActivity(
      groupId: gymGroup.id,
      displayName: 'Sam',
      payload: WorkoutActivityPayload(
        localSessionId: 10,
        programName: 'Endurance Running',
        dayName: 'Tempo 5K',
        workoutKind: CrewWorkoutKind.endurance,
        durationMinutes: 28,
        totalSets: 1,
        totalVolumeKg: 0,
        distanceMeters: 5000,
        streakDays: 5,
        finishedAt: DateTime.now().subtract(const Duration(minutes: 15)),
      ),
    );

    crewService.switchActiveUser('user-maya');
    await crewService.joinGroup(
      inviteCode: gymGroup.inviteCode,
      displayName: 'Maya',
    );
    await crewService.publishActivity(
      groupId: gymGroup.id,
      displayName: 'Maya',
      payload: WorkoutActivityPayload(
        localSessionId: 11,
        programName: 'Daily Mobility',
        dayName: 'Hip Flow',
        workoutKind: CrewWorkoutKind.mobility,
        durationMinutes: 20,
        totalSets: 4,
        totalVolumeKg: 0,
        distanceMeters: 0,
        streakDays: 3,
        finishedAt: DateTime.now().subtract(const Duration(hours: 2)),
      ),
    );

    crewService.switchActiveUser('user-liam');
    await crewService.joinGroup(
      inviteCode: gymGroup.inviteCode,
      displayName: 'Liam',
    );

    crewService.switchActiveUser('user-me');
    return gymGroup.id;
  }

  testWidgets('empty crew screen offers Create and Join actions', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('Train with friends, on your own schedule'), findsOneWidget);
    expect(find.text('Create a group'), findsOneWidget);
    expect(find.text('Join with invite code'), findsOneWidget);
  });

  testWidgets('empty crew screen renders offline notice', (
    tester,
  ) async {
    connectivity.setOnline(false);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(
      find.text(
        "You're offline. Connect to the internet to create or join a crew.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('empty crew screen shows server error instead of offline notice when online', (
    tester,
  ) async {
    final failingService = _FailingAuthCrewService(initialUserId: 'user-me');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          crewServiceProvider.overrideWithValue(failingService),
          connectivityMonitorProvider.overrideWithValue(connectivity),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const CrewScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text("Couldn't verify your session right now. Please try again."),
      findsOneWidget,
    );
    expect(
      find.text(
        "You're offline. Connect to the internet to create or join a crew.",
      ),
      findsNothing,
    );
  });

  testWidgets('empty crew screen works with default PlatformConnectivityMonitor', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          crewServiceProvider.overrideWithValue(crewService),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const CrewScreen()),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('Create a group'), findsOneWidget);
  });

  testWidgets('supports 4 friends, multiple groups, mixed routines, and reactions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await seedFourFriendCrew();
    final groups = await crewService.listMyGroups();
    final gymGroup = groups.first;
    final runGroup = groups.last;

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Both group chips appear in the multi-group switcher.
    expect(find.byKey(ValueKey('crew-chip-${gymGroup.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('crew-chip-${runGroup.id}')), findsOneWidget);

    // 4 members, invite code, and mixed activities appear on Morning Lifters.
    expect(find.text('4 members'), findsOneWidget);
    expect(find.text(gymGroup.formattedCode), findsOneWidget);
    expect(find.text('Tempo 5K'), findsOneWidget);
    expect(find.text('Endurance Running'), findsOneWidget);
    expect(find.text('Hip Flow'), findsOneWidget);

    // Toggle 🔥 reaction on the first card and confirm count updates to 1.
    final firePill = find.text('🔥').first;
    await tester.ensureVisible(firePill);
    await tester.tap(firePill);
    await tester.pumpAndSettle();
    expect(find.text('1'), findsAtLeast(1));

    // Switch to the second group.
    final runChip = find.byKey(ValueKey('crew-chip-${runGroup.id}'));
    await tester.ensureVisible(runChip);
    await tester.tap(runChip);
    await tester.pumpAndSettle();
    expect(find.text(runGroup.formattedCode), findsOneWidget);
    expect(find.text('Tempo 5K'), findsNothing);
  });

  testWidgets('renders offline cached feed, pending-sync banner, and reaction pending dot even at count 0', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final groupId = await seedFourFriendCrew();
    final feed = await crewService.fetchFeed(groupId);
    final activityId = feed.first.id;
    // Give user-me an existing 🔥 reaction before going offline.
    await crewService.setReaction(
      activityId: activityId,
      emoji: '🔥',
      present: true,
    );

    // Warm cache online first.
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.text('Tempo 5K'), findsOneWidget);

    // Go offline and verify cached banner renders.
    connectivity.setOnline(false);
    crewService.isOffline = true;
    await tester.pumpAndSettle();

    expect(find.textContaining('Offline · cached'), findsOneWidget);
    expect(find.text('Tempo 5K'), findsOneWidget);

    // Enqueue an offline workout into the outbox.
    final workoutRepo = WorkoutRepository(db);
    final sessionId = await workoutRepo.startSession(
      programId: 'split-gym-ul-4',
      weekId: 'w1',
      dayId: 'd1',
      dayName: 'Upper Offline',
    );
    await workoutRepo.finishSession(sessionId);
    final session = (await workoutRepo.getCompletedSessions()).first;
    final syncService = CrewSyncService(
      db: db,
      crewService: crewService,
      cacheRepo: CrewCacheRepository(db),
      connectivityMonitor: connectivity,
    );
    addTearDown(syncService.dispose);
    await syncService.enqueueCompletedSession(
      session: session,
      logs: const [],
      programName: 'Gym Upper / Lower',
      streakDays: 2,
      flushImmediately: false,
    );

    // Tap 🔥 offline to remove our existing reaction -> optimistic count becomes 0,
    // yet the pending reaction dot MUST stay visible!
    final fireFinder = find.text('🔥').first;
    await tester.ensureVisible(fireFinder);
    await tester.tap(fireFinder);
    await tester.pumpAndSettle();

    expect(
      find.byKey(ValueKey('reaction-pending-$activityId-🔥')),
      findsOneWidget,
    );
    expect(
      find.text('1 workout, 1 reaction queued — syncs automatically when online'),
      findsOneWidget,
    );

    // Restore connectivity -> pending indicators clear automatically.
    crewService.isOffline = false;
    connectivity.setOnline(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(
      find.byKey(ValueKey('reaction-pending-$activityId-🔥')),
      findsNothing,
    );
    expect(find.textContaining('queued — syncs automatically'), findsNothing);
  });

  testWidgets('offline create, join, edit name, rotate code, and leave fail gracefully without corrupting cache', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final group = await crewService.createGroup(
      name: 'Steady Crew',
      displayName: 'Alex',
    );

    // Load online first so group is cached.
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Go offline.
    connectivity.setOnline(false);
    crewService.isOffline = true;
    await tester.pumpAndSettle();

    // 1. Offline Create group sheet keeps sheet open & shows friendly error.
    await tester.tap(find.byKey(const ValueKey('crew-create-chip')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Offline Crew');
    await tester.enterText(find.byType(TextField).at(1), 'Alex');
    await tester.tap(find.text('Create & copy code'));
    await tester.pumpAndSettle();
    expect(
      find.text("You're offline. Connect to the internet to create a group."),
      findsOneWidget,
    );
    Navigator.of(tester.element(find.text('Create a group'))).pop();
    await tester.pumpAndSettle();

    // 2. Offline Join group sheet keeps sheet open & shows friendly error.
    await tester.tap(find.byKey(const ValueKey('crew-join-chip')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'K7M4QP');
    await tester.enterText(find.byType(TextField).at(1), 'Alex');
    await tester.tap(find.text('Join group'));
    await tester.pumpAndSettle();
    expect(
      find.text("You're offline. Connect to the internet to join this group."),
      findsOneWidget,
    );
    Navigator.of(tester.element(find.text('Join with invite code'))).pop();
    await tester.pumpAndSettle();

    // 3. Offline Edit display name shows SnackBar.
    await tester.tap(find.byTooltip('Group settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit display name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Alex B');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "You're offline. Connect to the internet to update your display name.",
      ),
      findsOneWidget,
    );
    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold).first),
    ).clearSnackBars();
    await tester.pumpAndSettle();

    // 4. Offline Regenerate invite code shows SnackBar.
    await tester.tap(find.byTooltip('Group settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Regenerate invite code'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "You're offline. Connect to the internet to rotate the invite code.",
      ),
      findsOneWidget,
    );
    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold).first),
    ).clearSnackBars();
    await tester.pumpAndSettle();

    // 5. Offline Leave group shows SnackBar and preserves cached group.
    await tester.tap(find.byTooltip('Group settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(
      find.text("You're offline. Connect to the internet to leave this group."),
      findsOneWidget,
    );
    expect(find.text(group.name), findsAtLeast(1));
  });

  testWidgets('renders dark mode on narrow 320px viewport without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await seedFourFriendCrew();

    await tester.pumpWidget(buildApp(theme: AppTheme.darkTheme));
    await tester.pumpAndSettle();

    connectivity.setOnline(false);
    crewService.isOffline = true;
    await tester.pumpAndSettle();

    expect(find.text('Morning Lifters'), findsAtLeast(1));
    expect(find.text('Tempo 5K'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
