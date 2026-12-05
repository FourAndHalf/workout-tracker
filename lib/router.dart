import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'core/widgets/animated_tab_container.dart';
import 'features/catalog/catalog_screen.dart';
import 'features/catalog/catalog_track_detail_screen.dart';
import 'features/crew/crew_screen.dart';
import 'features/explore/explore_screen.dart';
import 'features/history/session_detail_screen.dart';
import 'features/home/home_screen.dart';
import 'features/home/main_navigation_scaffold.dart';
import 'features/nutrition/nutrition_screen.dart';
import 'features/program/builder/track_builder_screen.dart';
import 'features/program/day_detail_screen.dart';
import 'features/program/program_list_screen.dart';
import 'features/progress/progress_hub_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/tokens/milestone_vault_screen.dart';

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);

final appRouter = GoRouter(
  navigatorKey: _rootNavigatorKey,
  initialLocation: '/',
  routes: [
    StatefulShellRoute(
      navigatorContainerBuilder: (context, navigationShell, children) {
        return AnimatedTabContainer(
          currentIndex: navigationShell.currentIndex,
          children: children,
        );
      },
      builder: (context, state, navigationShell) {
        return MainNavigationScaffold(
          navigationShell: navigationShell,
          currentLocation: state.uri.toString(),
        );
      },
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/programs',
              builder: (context, state) => const ProgramListScreen(),
              routes: [
                GoRoute(
                  path: ':programId/:dayId',
                  builder: (context, state) {
                    final programId = state.pathParameters['programId']!;
                    final dayId = state.pathParameters['dayId']!;
                    return DayDetailScreen(programId: programId, dayId: dayId);
                  },
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/explore',
              builder: (context, state) => const ExploreScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/progress',
              builder: (context, state) => const ProgressHubScreen(),
            ),
            // History lives under the Progress tab; the URL is unchanged.
            GoRoute(
              path: '/history/:sessionId',
              builder: (context, state) {
                final sessionId = int.parse(state.pathParameters['sessionId']!);
                return SessionDetailScreen(sessionId: sessionId);
              },
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/nutrition',
              builder: (context, state) => NutritionScreen(
                autoCapture: state.uri.queryParameters['capture'] == 'camera',
              ),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/settings',
      builder: (context, state) => const SettingsScreen(),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/crew',
      builder: (context, state) => const CrewScreen(),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/tokens',
      builder: (context, state) => const MilestoneVaultScreen(),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/catalog',
      builder: (context, state) => CatalogScreen(
        initialSegment: state.uri.queryParameters['tab'] == 'community' ? 1 : 0,
      ),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/catalog/:source/:trackId',
      builder: (context, state) => CatalogTrackDetailScreen(
        source: state.pathParameters['source']!,
        trackId: state.pathParameters['trackId']!,
      ),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/track-builder',
      builder: (context, state) => TrackBuilderScreen(
        cloneFromProgramId: state.uri.queryParameters['cloneFrom'],
      ),
    ),
    GoRoute(
      parentNavigatorKey: _rootNavigatorKey,
      path: '/track-builder/:programId',
      builder: (context, state) =>
          TrackBuilderScreen(programId: state.pathParameters['programId']),
    ),
  ],
);
