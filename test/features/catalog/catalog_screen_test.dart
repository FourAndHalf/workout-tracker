import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fitness_tracker/core/theme/app_theme.dart';
import 'package:fitness_tracker/core/widgets/accent.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/library_model.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/data/repositories/marketplace_repository.dart';
import 'package:fitness_tracker/data/repositories/program_repository.dart';
import 'package:fitness_tracker/features/catalog/catalog_providers.dart';
import 'package:fitness_tracker/features/catalog/catalog_screen.dart';
import 'package:fitness_tracker/features/catalog/catalog_track_detail_screen.dart';
import 'package:fitness_tracker/features/catalog/publish_track_sheet.dart';
import 'package:fitness_tracker/features/explore/explore_providers.dart';
import 'package:fitness_tracker/features/program/program_providers.dart';
import 'package:fitness_tracker/features/workout/providers/active_workout_session_notifier.dart';
import 'package:fitness_tracker/main.dart';
import 'package:fitness_tracker/services/marketplace_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _library = LibraryModel.fromJson(
  jsonDecode(File('assets/library/library.json').readAsStringSync())
      as Map<String, dynamic>,
);

ProgramModel _sampleTrack({
  String id = 'custom-track-1',
  String name = 'Hypertrophy Upper Lower',
  String? setting = 'gym',
  String? level = 'Intermediate',
  int daysPerWeek = 4,
  bool isRepeatingSplit = true,
  String sourceType = 'custom',
  String description = 'Balanced 4-day routine',
  int benchReps = 10,
}) {
  return ProgramModel(
    schemaVersion: 1,
    programId: id,
    programName: name,
    sourceType: sourceType,
    trackKind: isRepeatingSplit ? 'split' : 'program',
    isRepeatingSplit: isRepeatingSplit,
    setting: setting,
    level: level,
    daysPerWeek: daysPerWeek,
    description: description,
    weeks: [
      WeekModel(
        number: 1,
        id: '${id}_w1',
        title: 'Week 1',
        days: [
          DayModel(
            id: '${id}_d1',
            name: 'Upper A',
            order: 1,
            muscles: const ['chest', 'back'],
            blocks: [
              BlockModel(
                id: '${id}_b1',
                name: 'Primary Press',
                type: 'straight',
                targetSets: 3,
                restSeconds: 90,
                exercises: [
                  ExerciseModel(
                    id: '${id}_e1',
                    order: 1,
                    name: 'Barbell Bench Press',
                    prescription: '3 × $benchReps',
                    targetSets: 3,
                    repScheme: [benchReps],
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
}

/// Flushes real async I/O (Drift SQLite, rootBundle, SharedPreferences) as well
/// as widget frame animations.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
  });
  await tester.pump();
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
  });
  await tester.pump(const Duration(milliseconds: 300));
}

/// Pumps and yields to real async I/O until [finder] matches at least once.
Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 40; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    });
    await tester.pump();
  }
}

Widget _wrapApp({
  required AppDatabase db,
  required MarketplaceService marketplaceService,
  required Widget home,
  List<dynamic> extraOverrides = const [],
}) {
  return ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      libraryProvider.overrideWith((ref) async => _library),
      marketplaceServiceProvider.overrideWithValue(marketplaceService),
      ...extraOverrides.cast(),
    ],
    child: MaterialApp(theme: AppTheme.lightTheme, home: home),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() {
    rootBundle.clear();
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('CatalogScreen — Prebuilt segment', () {
    testWidgets(
      'lists all 4 programs and 8 splits, filters accurately, and has 0 coral AccentButtons',
      (tester) async {
        tester.view.physicalSize = const Size(430, 3200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final service = InMemoryMarketplaceService();

        await tester.pumpWidget(
          _wrapApp(
            db: db,
            marketplaceService: service,
            home: const CatalogScreen(),
          ),
        );
        await _settle(tester);

        // 0 coral AccentButtons on CatalogScreen.
        await _pumpUntilFound(
          tester,
          find.text('4 PROGRAMS · 8 SPLITS · OFFLINE READY'),
        );
        expect(find.byType(AccentButton), findsNothing);
        expect(
          find.text('4 PROGRAMS · 8 SPLITS · OFFLINE READY'),
          findsOneWidget,
        );

        for (final id in [
          ...ProgramRepository.bundledProgramAssets.keys,
          ...ProgramRepository.bundledSplitAssets.keys,
        ]) {
          expect(
            find.byKey(ValueKey('catalog-prebuilt-$id')),
            findsOneWidget,
            reason: 'Expected prebuilt card for $id',
          );
        }

        // Filter to Splits only.
        await tester.ensureVisible(
          find.byKey(const Key('catalog-filter-kind-split')),
        );
        await tester.tap(find.byKey(const Key('catalog-filter-kind-split')));
        await _settle(tester);
        expect(
          find.text('0 PROGRAMS · 8 SPLITS · OFFLINE READY'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('catalog-prebuilt-ffts-4week')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('catalog-prebuilt-split-gym-full-3')),
          findsOneWidget,
        );

        // Filter to Home setting -> 4 home splits.
        await tester.ensureVisible(
          find.byKey(const Key('catalog-filter-setting-home')),
        );
        await tester.tap(find.byKey(const Key('catalog-filter-setting-home')));
        await _settle(tester);
        expect(
          find.text('0 PROGRAMS · 4 SPLITS · OFFLINE READY'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('catalog-prebuilt-split-gym-full-3')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('catalog-prebuilt-split-home-full-3')),
          findsOneWidget,
        );

        // Filter to Programs only & search "Badminton Conditioning".
        await tester.ensureVisible(
          find.byKey(const Key('catalog-filter-setting-all')),
        );
        await tester.tap(find.byKey(const Key('catalog-filter-setting-all')));
        await tester.ensureVisible(
          find.byKey(const Key('catalog-filter-kind-program')),
        );
        await tester.tap(find.byKey(const Key('catalog-filter-kind-program')));
        await tester.enterText(
          find.byKey(const Key('catalog-search')),
          'Badminton Conditioning',
        );
        await _settle(tester);
        expect(
          find.byKey(
            const ValueKey('catalog-prebuilt-badminton-mobility-strength-12wk'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('catalog-prebuilt-mobility-10min')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'enrolling a prebuilt split from detail saves to SQLite, selects it, and shows Active badge',
      (tester) async {
        tester.view.physicalSize = const Size(430, 3200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final service = InMemoryMarketplaceService();

        late WidgetRef capturedRef;
        await tester.pumpWidget(
          _wrapApp(
            db: db,
            marketplaceService: service,
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const CatalogScreen();
              },
            ),
          ),
        );
        await _settle(tester);
        await _pumpUntilFound(
          tester,
          find.text('4 PROGRAMS · 8 SPLITS · OFFLINE READY'),
        );
        expect(
          find.text('4 PROGRAMS · 8 SPLITS · OFFLINE READY'),
          findsOneWidget,
        );

        // Tap the 3-day Gym Full Body split.
        final gymFull3Finder = find.byKey(
          const ValueKey('catalog-prebuilt-split-gym-full-3'),
        );
        await tester.scrollUntilVisible(
          gymFull3Finder,
          300,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(gymFull3Finder);
        await _settle(tester);
        await _pumpUntilFound(tester, find.byKey(const Key('weeklySets')));

        // Detail screen renders WeeklySetsCard + 1 coral AccentButton.
        expect(find.byKey(const Key('weeklySets')), findsOneWidget);
        expect(find.text('Full Body A'), findsOneWidget);
        final accentButtons = find
            .byType(AccentButton)
            .evaluate()
            .map((e) => e.widget as AccentButton)
            .where((b) => b.onPressed != null)
            .toList();
        expect(accentButtons.length, 1);
        expect(accentButtons.first.label, 'Use this track');

        // Enroll split.
        await tester.tap(find.byKey(const Key('catalog-primary-action')));
        await _settle(tester);

        final saved = await tester.runAsync(
          () => ProgramRepository(db).getSavedTracks(),
        );
        expect(saved!.any((t) => t.programId == 'split-gym-full-3'), isTrue);
        expect(
          capturedRef.read(selectedProgramIdProvider),
          'split-gym-full-3',
        );

        // Back on CatalogScreen, card shows Active badge.
        final splitCard = find.byKey(
          const ValueKey('catalog-prebuilt-split-gym-full-3'),
        );
        expect(
          find.descendant(of: splitCard, matching: find.text('Active')),
          findsOneWidget,
        );
      },
    );
  });

  group('CatalogScreen — Community segment', () {
    testWidgets(
      'lists published tracks, supports search/filter/sort/pagination, offline/unconfigured banners, and empty states',
      (tester) async {
        tester.view.physicalSize = const Size(430, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var clock = DateTime.utc(2026, 1, 1, 12, 0);
        final service = InMemoryMarketplaceService(
          initialUserId: 'author-1',
          now: () {
            clock = clock.add(const Duration(minutes: 1));
            return clock;
          },
        );

        // Seed 23 tracks so pagination ("Load more") triggers (page size = 20).
        for (var i = 1; i <= 23; i++) {
          final isSpecial = i == 23;
          final published = await service.publishTrack(
            authorDisplayName: isSpecial ? 'Coach Maya' : 'Coach $i',
            title: isSpecial ? 'Kettlebell Home Flow' : 'Gym Strength Block $i',
            description: isSpecial
                ? 'Minimal equipment home conditioning'
                : 'Progressive overload block $i',
            trackKind: isSpecial ? 'split' : 'program',
            isRepeatingSplit: isSpecial,
            setting: isSpecial ? 'home' : 'gym',
            level: isSpecial ? 'Beginner' : 'Intermediate',
            daysPerWeek: isSpecial ? 3 : 4,
            durationWeeks: isSpecial ? 1 : 4,
            tags: isSpecial ? const ['kettlebell', 'home'] : const ['barbell'],
            payloadJson: _sampleTrack(
              id: 'seed-$i',
              name: isSpecial ? 'Kettlebell Home Flow' : 'Gym Strength Block $i',
              isRepeatingSplit: isSpecial,
            ).toJson(),
            exerciseCount: 1,
          );
          if (!isSpecial) {
            service.switchActiveUser('importer-$i');
            await service.recordImport(trackId: published.track.id, version: 1);
            service.switchActiveUser('author-1');
          }
        }

        await tester.pumpWidget(
          _wrapApp(
            db: db,
            marketplaceService: service,
            home: const CatalogScreen(initialSegment: 1),
          ),
        );
        await _settle(tester);

        await _pumpUntilFound(tester, find.text('Gym Strength Block 22'));

        // First page shows newest 20 of the 1-import tracks + Load more button.
        expect(find.text('Gym Strength Block 22'), findsOneWidget);
        expect(find.text('by Coach 22'), findsOneWidget);
        expect(find.text('v1'), findsWidgets);
        expect(find.text('1 import'), findsWidgets);
        expect(find.text('Kettlebell Home Flow'), findsNothing);

        final communityScrollable = find.byType(Scrollable).last;
        await tester.scrollUntilVisible(
          find.byKey(const Key('catalog-load-more')),
          400,
          scrollable: communityScrollable,
        );
        expect(find.byKey(const Key('catalog-load-more')), findsOneWidget);

        // Load page 2.
        await tester.tap(find.byKey(const Key('catalog-load-more')));
        await _settle(tester);
        await tester.scrollUntilVisible(
          find.text('Kettlebell Home Flow'),
          400,
          scrollable: communityScrollable,
        );
        expect(find.text('Kettlebell Home Flow'), findsOneWidget);
        expect(find.text('by Coach Maya'), findsOneWidget);
        expect(find.text('kettlebell'), findsOneWidget);

        // Filter by search tag + Home setting + Newest sort.
        await tester.ensureVisible(
          find.byKey(const Key('catalog-filter-setting-home')),
        );
        await tester.tap(find.byKey(const Key('catalog-filter-setting-home')));
        await tester.ensureVisible(
          find.byKey(const Key('catalog-sort-newest')),
        );
        await tester.tap(find.byKey(const Key('catalog-sort-newest')));
        await tester.enterText(
          find.byKey(const Key('catalog-search')),
          'kettlebell',
        );
        await _settle(tester);
        expect(find.text('Kettlebell Home Flow'), findsOneWidget);
        expect(find.text('Gym Strength Block 22'), findsNothing);

        // Empty state when search matches nothing.
        await tester.enterText(
          find.byKey(const Key('catalog-search')),
          'nonexistent-xyz',
        );
        await _settle(tester);
        expect(find.text('No community tracks found'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const Key('catalog-clear-filters')),
        );
        await tester.tap(find.byKey(const Key('catalog-clear-filters')));
        await _settle(tester);
        expect(find.text('Kettlebell Home Flow'), findsOneWidget);

        // Offline banner with cached tracks (popular sort was cached at start).
        service.isOffline = true;
        await tester.ensureVisible(
          find.byKey(const Key('catalog-sort-popular')),
        );
        await tester.tap(find.byKey(const Key('catalog-sort-popular')));
        await _settle(tester);
        expect(
          find.byKey(const Key('catalog-community-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Showing cached tracks'), findsOneWidget);

        // Unconfigured banner.
        await tester.pumpWidget(
          _wrapApp(
            db: db,
            marketplaceService: const UnconfiguredMarketplaceService(),
            home: const CatalogScreen(initialSegment: 1),
          ),
        );
        await _settle(tester);
        expect(
          find.byKey(const Key('catalog-community-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('unconfigured'), findsOneWidget);
      },
    );
  });

  group('CatalogTrackDetailScreen — Import, Update, Report & Active Guard', () {
    testWidgets(
      'imports community track, updates to v2, enforces active-workout guard, and hides reported tracks',
      (tester) async {
        tester.view.physicalSize = const Size(430, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final service = InMemoryMarketplaceService(initialUserId: 'author-1');

        final published = await service.publishTrack(
          authorDisplayName: 'Coach Lee',
          title: 'Upper Lower Power',
          description: 'Classic 4-day split',
          trackKind: 'split',
          isRepeatingSplit: true,
          setting: 'gym',
          level: 'Intermediate',
          daysPerWeek: 4,
          durationWeeks: 1,
          tags: const ['upper-lower'],
          payloadJson: _sampleTrack(id: 'src-1', benchReps: 8).toJson(),
          exerciseCount: 1,
        );
        final trackId = published.track.id;

        // Switch to another athlete who browses, imports, updates, and reports.
        service.switchActiveUser('athlete-2');

        late WidgetRef capturedRef;
        await tester.pumpWidget(
          _wrapApp(
            db: db,
            marketplaceService: service,
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return CatalogTrackDetailScreen(
                  source: 'community',
                  trackId: trackId,
                );
              },
            ),
          ),
        );
        await _settle(tester);

        expect(find.text('Upper Lower Power'), findsOneWidget);
        expect(find.text('Import & Use'), findsOneWidget);

        // Import v1.
        await tester.tap(find.byKey(const Key('catalog-primary-action')));
        await _settle(tester);

        final savedV1 = await tester.runAsync(
          () => ProgramRepository(db).getSavedTracks(),
        );
        expect(savedV1!.length, 1);
        final localProgramId = savedV1.first.programId;
        expect(savedV1.first.sourceType, 'marketplace');
        expect(savedV1.first.marketplaceTrackId, trackId);
        expect(savedV1.first.marketplaceVersion, 1);
        expect(capturedRef.read(selectedProgramIdProvider), localProgramId);

        // Author publishes v2.
        service.switchActiveUser('author-1');
        await service.publishNewVersion(
          trackId: trackId,
          title: 'Upper Lower Power',
          description: 'Classic 4-day split',
          trackKind: 'split',
          isRepeatingSplit: true,
          setting: 'gym',
          level: 'Intermediate',
          daysPerWeek: 4,
          durationWeeks: 1,
          tags: const ['upper-lower'],
          payloadJson: _sampleTrack(id: 'src-1', benchReps: 12).toJson(),
          exerciseCount: 1,
          changelog: 'Bumped bench reps to 12',
        );
        service.switchActiveUser('athlete-2');

        // Re-open detail and verify Update to v2.
        capturedRef.invalidate(
          catalogTrackDetailProvider((source: 'community', trackId: trackId)),
        );
        await _settle(tester);
        expect(find.text('Update to v2'), findsOneWidget);
        expect(find.text('Bumped bench reps to 12'), findsOneWidget);

        // Start an active workout on localProgramId -> guard must block Update and Remove.
        capturedRef.read(activeWorkoutSessionProvider.notifier).start(
          programId: localProgramId,
          dayId: '${localProgramId}_d1',
          dayName: 'Upper A',
          startTime: DateTime.now(),
        );
        await _settle(tester);

        expect(
          find.byKey(const Key('catalog-active-workout-guard-banner')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('catalog-primary-action')));
        await _settle(tester);
        expect(
          find.text(
            'Finish or discard your active workout before modifying this track.',
          ),
          findsOneWidget,
        );
        final stillV1 = await tester.runAsync(
          () => ProgramRepository(db).getSavedTrackById(localProgramId),
        );
        expect(stillV1?.marketplaceVersion, 1);

        await tester.tap(find.byKey(const Key('catalog-remove-action')));
        await _settle(tester);
        expect(
          find.text(
            'Finish or discard your active workout before modifying this track.',
          ),
          findsOneWidget,
        );
        expect(
          await tester.runAsync(
            () => ProgramRepository(db).getSavedTrackById(localProgramId),
          ),
          isNotNull,
        );

        // Clear active workout -> Update to v2 succeeds.
        capturedRef.read(activeWorkoutSessionProvider.notifier).clear();
        await _settle(tester);

        await tester.tap(find.byKey(const Key('catalog-primary-action')));
        await _settle(tester);
        final savedV2 = await tester.runAsync(
          () => ProgramRepository(db).getSavedTrackById(localProgramId),
        );
        expect(savedV2?.marketplaceVersion, 2);
        expect(find.text('Open in Programs'), findsOneWidget);

        // Report track -> opens reason picker and hides track from Community feed.
        await tester.tap(find.byKey(const Key('catalog-report-action')));
        await _settle(tester);
        await tester.tap(
          find.byKey(const ValueKey('report-reason-broken_plan')),
        );
        await tester.enterText(
          find.byKey(const Key('report-details-input')),
          'Missing warmups',
        );
        await tester.tap(find.byKey(const Key('report-submit-button')));
        await _settle(tester);

        final repo = MarketplaceRepository(
          programRepository: ProgramRepository(db),
          marketplaceService: service,
          db: db,
        );
        final reportedIds = await tester.runAsync(
          () => repo.getLocallyReportedTrackIds(),
        );
        expect(reportedIds, contains(trackId));
        final feedAfterReport = await tester.runAsync(
          () => repo.listCommunityTracks(),
        );
        expect(
          feedAfterReport!.tracks.any((t) => t.id == trackId),
          isFalse,
        );
      },
    );

    testWidgets(
      'Remove deletes saved track and clears selection when no tracks remain',
      (tester) async {
        tester.view.physicalSize = const Size(430, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final service = InMemoryMarketplaceService();
        final programRepo = ProgramRepository(db);
        await tester.runAsync(
          () => programRepo.enrollBundledTrack('split-gym-full-3'),
        );

        await tester.pumpWidget(
          _wrapApp(
            db: db,
            marketplaceService: service,
            home: const CatalogTrackDetailScreen(
              source: 'prebuilt',
              trackId: 'split-gym-full-3',
            ),
            extraOverrides: [
              initialProgramIdProvider.overrideWithValue('split-gym-full-3'),
            ],
          ),
        );
        await _settle(tester);

        await _pumpUntilFound(
          tester,
          find.byKey(const Key('catalog-remove-action')),
        );
        await tester.tap(find.byKey(const Key('catalog-remove-action')));
        await _settle(tester);
        expect(find.text('Remove "Gym Full Body"?'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
        await _settle(tester);

        final remaining = await tester.runAsync(
          () => programRepo.getSavedTracks(),
        );
        expect(remaining, isEmpty);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(CatalogTrackDetailScreen)),
        );
        expect(container.read(selectedProgramIdProvider), isNull);
        final prefs = await tester.runAsync(SharedPreferences.getInstance);
        expect(prefs!.getString(selectedProgramPreferenceKey), isNull);
      },
    );
  });

  group('showPublishTrackSheet', () {
    testWidgets(
      'blocks non-custom tracks, publishes custom track, writes back metadata, and publishes v2',
      (tester) async {
        tester.view.physicalSize = const Size(430, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final service = InMemoryMarketplaceService(initialUserId: 'creator-1');
        final programRepo = ProgramRepository(db);

        final customTrack = (await tester.runAsync(
          () => programRepo.saveCustomTrack(
            _sampleTrack(id: 'custom-pub-1', name: 'Push Pull Power'),
            bumpVersionIfExists: false,
          ),
        ))!;
        final bundledTrack = (await tester.runAsync(
          () => programRepo.enrollBundledTrack('split-gym-full-3'),
        ))!;

        await tester.pumpWidget(
          _wrapApp(
            db: db,
            marketplaceService: service,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => Column(
                  children: [
                    ElevatedButton(
                      key: const Key('open-publish-bundled'),
                      onPressed: () =>
                          showPublishTrackSheet(context, ref, bundledTrack),
                      child: const Text('Publish Bundled'),
                    ),
                    ElevatedButton(
                      key: const Key('open-publish-custom'),
                      onPressed: () async {
                        final latest =
                            await ref
                                .read(programRepositoryProvider)
                                .getSavedTrackById(customTrack.programId) ??
                            customTrack;
                        if (!context.mounted) return;
                        await showPublishTrackSheet(context, ref, latest);
                      },
                      child: const Text('Publish Custom'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await _settle(tester);

        // Non-custom track is blocked.
        await tester.tap(find.byKey(const Key('open-publish-bundled')));
        await _settle(tester);
        expect(
          find.text('Only custom tracks can be published to the marketplace.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('publish-submit-button')), findsNothing);

        // Open publish sheet for custom track.
        await tester.tap(find.byKey(const Key('open-publish-custom')));
        await _settle(tester);

        await tester.enterText(
          find.byKey(const Key('publish-author-field')),
          'Alex Coach',
        );
        await tester.enterText(
          find.byKey(const Key('publish-tags-field')),
          'strength, hypertrophy',
        );
        await tester.tap(find.byKey(const ValueKey('publish-setting-both')));
        await tester.tap(find.byKey(const Key('publish-submit-button')));
        await _settle(tester);

        final afterPublish = await tester.runAsync(
          () => programRepo.getSavedTrackById(customTrack.programId),
        );
        expect(afterPublish?.marketplaceTrackId, isNotNull);
        expect(afterPublish?.marketplaceVersion, 1);
        expect(afterPublish?.authorUserId, 'creator-1');
        expect(afterPublish?.setting, 'both');

        final listed = await service.listTracks();
        expect(listed.length, 1);
        expect(listed.first.title, 'Push Pull Power');
        expect(listed.first.authorDisplayName, 'Alex Coach');
        expect(listed.first.tags, ['strength', 'hypertrophy']);

        // Open sheet again -> publishes v2 with changelog.
        await tester.tap(find.byKey(const Key('open-publish-custom')));
        await _settle(tester);
        expect(find.text('Publish update'), findsOneWidget);
        expect(find.text('Publish v2'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('publish-changelog-field')),
          'Added extra chest volume',
        );
        await tester.tap(find.byKey(const Key('publish-submit-button')));
        await _settle(tester);

        final afterV2 = await tester.runAsync(
          () => programRepo.getSavedTrackById(customTrack.programId),
        );
        expect(afterV2?.marketplaceVersion, 2);
        final detailV2 = await service.getTrackDetail(
          afterV2!.marketplaceTrackId!,
        );
        expect(detailV2?.track.latestVersion, 2);
        expect(detailV2?.latestVersion.changelog, 'Added extra chest volume');
      },
    );
  });
}
