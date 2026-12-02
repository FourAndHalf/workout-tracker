import 'package:drift/native.dart';
import 'package:fitness_tracker/core/theme/app_theme.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/crew_model.dart';
import 'package:fitness_tracker/data/repositories/crew_cache_repository.dart';
import 'package:fitness_tracker/features/crew/crew_providers.dart';
import 'package:fitness_tracker/features/crew/widgets/home_crew_card.dart';
import 'package:fitness_tracker/services/connectivity_monitor.dart';
import 'package:fitness_tracker/services/crew_service.dart';
import 'package:fitness_tracker/services/crew_sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubCrewNotifier extends CrewNotifier {
  _StubCrewNotifier(
    super.service,
    super.syncService,
    super.cacheRepo,
    super.connectivity,
    CrewState initialState,
  ) : super(autoLoad: false) {
    state = initialState;
  }
}

void main() {
  late AppDatabase db;
  late InMemoryCrewService crewService;
  late CrewCacheRepository cacheRepo;
  late FakeConnectivityMonitor connectivity;
  late CrewSyncService syncService;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    crewService = InMemoryCrewService(initialUserId: 'user-me');
    cacheRepo = CrewCacheRepository(db);
    connectivity = FakeConnectivityMonitor(initialOnline: true);
    syncService = CrewSyncService(
      db: db,
      crewService: crewService,
      cacheRepo: cacheRepo,
      connectivityMonitor: connectivity,
    );
  });

  tearDown(() async {
    syncService.dispose();
    connectivity.dispose();
    await db.close();
  });

  CrewGroup makeGroup(String id, String name, String code) => CrewGroup(
    id: id,
    name: name,
    inviteCode: code,
    ownerId: 'user-me',
    createdAt: DateTime(2026, 11, 1),
  );

  Widget buildCard(CrewState crewState, {VoidCallback? onNavigated}) {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: HomeCrewCard(),
            ),
          ),
        ),
        GoRoute(
          path: '/crew',
          builder: (context, state) {
            onNavigated?.call();
            return const Scaffold(body: Text('Crew Route Destination'));
          },
        ),
      ],
    );

    return ProviderScope(
      overrides: [
        crewProvider.overrideWith(
          (ref) => _StubCrewNotifier(
            crewService,
            syncService,
            cacheRepo,
            connectivity,
            crewState,
          ),
        ),
      ],
      child: MaterialApp.router(
        theme: AppTheme.lightTheme,
        routerConfig: router,
      ),
    );
  }

  testWidgets('renders unjoined state and navigates to /crew on tap', (
    tester,
  ) async {
    var navigated = false;
    await tester.pumpWidget(
      buildCard(
        const CrewState(isLoading: false, isConfigured: true),
        onNavigated: () => navigated = true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Training Crew'), findsOneWidget);
    expect(
      find.text('Share workouts with friends using an invite code'),
      findsOneWidget,
    );

    await tester.tap(find.byType(HomeCrewCard));
    await tester.pumpAndSettle();

    expect(navigated, isTrue);
    expect(find.text('Crew Route Destination'), findsOneWidget);
  });

  testWidgets('renders single-group invite prompt', (tester) async {
    final g1 = makeGroup('g1', 'Morning Lifters', 'K7M4QP');

    await tester.pumpWidget(
      buildCard(
        CrewState(
          isLoading: false,
          isConfigured: true,
          groups: [g1],
          selectedGroupId: g1.id,
          members: [
            CrewMember(
              groupId: g1.id,
              userId: 'user-me',
              displayName: 'Alex',
              role: 'owner',
              joinedAt: DateTime(2026, 11, 1),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Morning Lifters'), findsOneWidget);
    expect(find.text('Share code K7M-4QP to invite friends'), findsOneWidget);
  });

  testWidgets('renders multi-group and queued badges with latest activity', (
    tester,
  ) async {
    final g1 = makeGroup('g1', 'Morning Lifters', 'K7M4QP');
    final g2 = makeGroup('g2', 'Weekend Runners', 'R9T2WX');

    await tester.pumpWidget(
      buildCard(
        CrewState(
          isLoading: false,
          isConfigured: true,
          groups: [g1, g2],
          selectedGroupId: g1.id,
          pendingSyncCount: 2,
          activities: [
            CrewActivity(
              id: 'a1',
              groupId: g1.id,
              userId: 'u2',
              localSessionId: 5,
              displayName: 'Sam',
              programName: 'Endurance Running',
              dayName: 'Tempo 5K',
              workoutKind: CrewWorkoutKind.endurance,
              durationMinutes: 25,
              totalSets: 1,
              totalVolumeKg: 0,
              distanceMeters: 5000,
              streakDays: 3,
              finishedAt: DateTime.now().subtract(const Duration(minutes: 10)),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2 groups'), findsOneWidget);
    expect(find.text('2 queued'), findsOneWidget);
    expect(find.textContaining('Sam finished Tempo 5K'), findsOneWidget);
  });

  testWidgets('renders Cached badge when offline without pending items and fits 320px width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final g1 = makeGroup('g1', 'Morning Lifters Very Long Crew Name', 'K7M4QP');
    await tester.pumpWidget(
      buildCard(
        CrewState(
          isLoading: false,
          isConfigured: true,
          isOffline: true,
          isShowingCachedData: true,
          groups: [g1],
          selectedGroupId: g1.id,
          members: [
            CrewMember(
              groupId: g1.id,
              userId: 'user-me',
              displayName: 'Alex',
              role: 'owner',
              joinedAt: DateTime(2026, 11, 1),
            ),
            CrewMember(
              groupId: g1.id,
              userId: 'u2',
              displayName: 'Sam',
              role: 'member',
              joinedAt: DateTime(2026, 11, 2),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cached'), findsOneWidget);
    expect(find.text('2 members · ready for this week'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
