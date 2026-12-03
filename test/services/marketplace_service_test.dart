import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/marketplace_model.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/data/repositories/marketplace_repository.dart';
import 'package:fitness_tracker/data/repositories/program_repository.dart';
import 'package:fitness_tracker/data/repositories/workout_repository.dart';
import 'package:fitness_tracker/services/marketplace_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

ProgramModel _validCustomTrack({
  String id = 'custom-1',
  String name = 'Hypertrophy Upper Lower',
  String? setting = 'gym',
  String? level = 'Intermediate',
  int daysPerWeek = 4,
  bool isRepeatingSplit = true,
  String? sourceType = 'custom',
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
    description: 'Balanced 4-day routine',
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
            blocks: [
              BlockModel(
                id: '${id}_b1',
                name: 'Main Press',
                type: 'straight',
                targetSets: 3,
                restSeconds: 90,
                exercises: [
                  ExerciseModel(
                    id: '${id}_e1',
                    order: 1,
                    name: 'Barbell Bench Press',
                    targetSets: 3,
                    repScheme: [8, 10],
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PostgREST query escaping & error mapping', () {
    test('escapes PostgREST filter metacharacters in search queries', () {
      expect(escapePostgrestFilterValue('   '), '');
      expect(
        escapePostgrestFilterValue(r'Push, Pull (Gym) 100%_test\v2'),
        r'Push\, Pull \(Gym\) 100\%\_test\\v2',
      );
      expect(buildPostgrestSearchOrFilter('   '), isNull);
      expect(
        buildPostgrestSearchOrFilter('A,B(1)%_\\'),
        r'title.ilike.%A\,B\(1\)\%\_\\%,description.ilike.%A\,B\(1\)\%\_\\%',
      );
    });

    test('friendlyMarketplaceError maps offline, Postgres, and auth errors', () {
      expect(
        friendlyMarketplaceError(
          const SocketException('Failed host lookup'),
          action: 'load tracks',
        ),
        "You're offline. Connect to the internet to load tracks.",
      );
      expect(
        friendlyMarketplaceError(const MarketplaceException('Custom message')),
        'Custom message',
      );
      expect(
        friendlyMarketplaceError(
          const PostgrestException(message: 'You cannot report your own track'),
        ),
        'You cannot report your own track.',
      );
      expect(
        friendlyMarketplaceError(
          const PostgrestException(
            message: 'Cannot publish a new version of a hidden or removed track',
          ),
        ),
        'This track is no longer published.',
      );
      expect(
        friendlyMarketplaceError(const AuthException('invalid')),
        "Couldn't verify your session right now. Please try again.",
      );
    });
  });

  group('UnconfiguredMarketplaceService', () {
    test('returns empty reads and throws MarketplaceNotConfiguredException on writes', () async {
      const service = UnconfiguredMarketplaceService();
      expect(service.isConfigured, isFalse);
      expect(service.currentUserId, isNull);
      expect(await service.listTracks(), isEmpty);
      expect(await service.getTrackDetail('any'), isNull);

      await expectLater(
        service.ensureSignedIn(),
        throwsA(isA<MarketplaceNotConfiguredException>()),
      );
      await expectLater(
        service.publishTrack(
          authorDisplayName: 'Alex',
          title: 'Test Track',
          trackKind: 'split',
          isRepeatingSplit: true,
          daysPerWeek: 3,
          durationWeeks: 1,
          payloadJson: const {'weeks': [{}]},
          exerciseCount: 1,
        ),
        throwsA(isA<MarketplaceNotConfiguredException>()),
      );
    });
  });

  group('InMemoryMarketplaceService', () {
    late DateTime now;
    late InMemoryMarketplaceService service;

    setUp(() {
      now = DateTime.utc(2026, 11, 1, 9, 0);
      service = InMemoryMarketplaceService(
        initialUserId: 'author-1',
        now: () => now,
      );
    });

    test('publish, version bump, ownership, and unpublish lifecycle', () async {
      final track = _validCustomTrack();
      final published = await service.publishTrack(
        authorDisplayName: 'Alex',
        title: track.programName,
        description: track.description ?? '',
        trackKind: 'split',
        isRepeatingSplit: true,
        setting: 'gym',
        level: 'Intermediate',
        daysPerWeek: 4,
        durationWeeks: 1,
        tags: const ['upper-lower', 'strength'],
        payloadJson: track.toJson(),
        exerciseCount: 1,
      );

      expect(published.track.latestVersion, 1);
      expect(published.track.authorId, 'author-1');
      expect(published.version.version, 1);

      // Non-author cannot publish new version or unpublish.
      service.switchActiveUser('other-user');
      await expectLater(
        service.publishNewVersion(
          trackId: published.track.id,
          title: 'Hijacked',
          trackKind: 'split',
          isRepeatingSplit: true,
          daysPerWeek: 4,
          durationWeeks: 1,
          payloadJson: track.toJson(),
          exerciseCount: 1,
        ),
        throwsA(isA<MarketplaceException>()),
      );
      await expectLater(
        service.unpublishTrack(published.track.id),
        throwsA(isA<MarketplaceException>()),
      );

      // Author publishes v2 while v1 snapshot stays immutable.
      service.switchActiveUser('author-1');
      now = now.add(const Duration(hours: 2));
      final updatedPayload = track.copyWith(programName: 'Upper Lower v2').toJson();
      final v2 = await service.publishNewVersion(
        trackId: published.track.id,
        title: 'Upper Lower v2',
        description: 'Updated accessories',
        trackKind: 'split',
        isRepeatingSplit: true,
        setting: 'gym',
        level: 'Intermediate',
        daysPerWeek: 4,
        durationWeeks: 1,
        payloadJson: updatedPayload,
        exerciseCount: 2,
        changelog: 'Added arm isolation',
      );
      expect(v2.track.latestVersion, 2);
      expect(v2.version.version, 2);

      final detail = await service.getTrackDetail(published.track.id);
      expect(detail, isNotNull);
      expect(detail!.versions.map((v) => v.version), [2, 1]);
      expect(detail.versions.last.payloadJson['programName'], track.programName);

      // Unpublish removes from discovery and blocks further version bumps.
      await service.unpublishTrack(published.track.id);
      expect(await service.listTracks(), isEmpty);
      await expectLater(
        service.publishNewVersion(
          trackId: published.track.id,
          title: 'Upper Lower v3',
          trackKind: 'split',
          isRepeatingSplit: true,
          daysPerWeek: 4,
          durationWeeks: 1,
          payloadJson: updatedPayload,
          exerciseCount: 2,
        ),
        throwsA(isA<MarketplaceException>()),
      );
    });

    test('discovery filtering, sorting, and pagination', () async {
      final basePayload = _validCustomTrack().toJson();

      final p1 = await service.publishTrack(
        authorDisplayName: 'Alex',
        title: 'Gym PPL',
        description: 'Classic 6-day push pull legs',
        trackKind: 'split',
        isRepeatingSplit: true,
        setting: 'gym',
        level: 'Intermediate',
        daysPerWeek: 6,
        durationWeeks: 1,
        tags: const ['hypertrophy'],
        payloadJson: basePayload,
        exerciseCount: 6,
      );
      now = now.add(const Duration(minutes: 10));
      final p2 = await service.publishTrack(
        authorDisplayName: 'Sam',
        title: 'Home & Gym Mobility',
        description: 'Daily mobility routine',
        trackKind: 'program',
        isRepeatingSplit: false,
        setting: 'both',
        level: 'Beginner',
        daysPerWeek: 3,
        durationWeeks: 4,
        tags: const ['mobility'],
        payloadJson: basePayload,
        exerciseCount: 4,
      );
      now = now.add(const Duration(minutes: 10));
      final p3 = await service.publishTrack(
        authorDisplayName: 'Sam',
        title: 'Home Bodyweight 3x',
        description: 'Zero equipment',
        trackKind: 'split',
        isRepeatingSplit: true,
        setting: 'home',
        level: 'Beginner',
        daysPerWeek: 3,
        durationWeeks: 1,
        tags: const ['calisthenics'],
        payloadJson: basePayload,
        exerciseCount: 5,
      );

      // Give p1 2 imports and p3 1 import.
      service.switchActiveUser('u-a');
      await service.recordImport(trackId: p1.track.id, version: 1);
      await service.recordImport(trackId: p3.track.id, version: 1);
      service.switchActiveUser('u-b');
      await service.recordImport(trackId: p1.track.id, version: 1);

      final popular = await service.listTracks(
        const MarketplaceQuery(sort: MarketplaceSort.popular),
      );
      expect(popular.map((t) => t.id), [p1.track.id, p3.track.id, p2.track.id]);

      final newest = await service.listTracks(
        const MarketplaceQuery(sort: MarketplaceSort.newest),
      );
      expect(newest.map((t) => t.id), [p3.track.id, p2.track.id, p1.track.id]);

      // Pagination.
      final page2 = await service.listTracks(
        const MarketplaceQuery(sort: MarketplaceSort.newest, limit: 1, offset: 1),
      );
      expect(page2.map((t) => t.id), [p2.track.id]);

      // Setting 'home' matches 'home' AND 'both'.
      final homeTracks = await service.listTracks(
        const MarketplaceQuery(setting: 'home'),
      );
      expect(homeTracks.map((t) => t.id).toSet(), {p2.track.id, p3.track.id});

      // Tag & search filter.
      final calisthenics = await service.listTracks(
        const MarketplaceQuery(search: 'calisthenics'),
      );
      expect(calisthenics.map((t) => t.id), [p3.track.id]);
    });

    test('recordImport deduplicates per user', () async {
      final published = await service.publishTrack(
        authorDisplayName: 'Alex',
        title: 'Import Count Track',
        trackKind: 'program',
        isRepeatingSplit: false,
        daysPerWeek: 3,
        durationWeeks: 4,
        payloadJson: _validCustomTrack().toJson(),
        exerciseCount: 3,
      );

      service.switchActiveUser('user-2');
      await service.recordImport(trackId: published.track.id, version: 1);
      await service.recordImport(trackId: published.track.id, version: 1);
      expect(service.getTrackUnfiltered(published.track.id)!.importCount, 1);

      service.switchActiveUser('user-3');
      await service.recordImport(trackId: published.track.id, version: 1);
      expect(service.getTrackUnfiltered(published.track.id)!.importCount, 2);
    });

    test('reportTrack rejects self-report, deduplicates, auto-hides at 5, and blocks version bump', () async {
      final published = await service.publishTrack(
        authorDisplayName: 'Alex',
        title: 'Moderated Track',
        trackKind: 'split',
        isRepeatingSplit: true,
        daysPerWeek: 4,
        durationWeeks: 1,
        payloadJson: _validCustomTrack().toJson(),
        exerciseCount: 1,
      );

      // Author cannot self-report.
      await expectLater(
        service.reportTrack(
          trackId: published.track.id,
          reason: MarketplaceReportReason.spam,
        ),
        throwsA(isA<MarketplaceException>()),
      );

      // Duplicate report by same user increments count only once.
      service.switchActiveUser('reporter-1');
      await service.reportTrack(
        trackId: published.track.id,
        reason: MarketplaceReportReason.spam,
      );
      await service.reportTrack(
        trackId: published.track.id,
        reason: MarketplaceReportReason.brokenPlan,
      );
      expect(service.getTrackUnfiltered(published.track.id)!.reportCount, 1);
      expect(
        service.getTrackUnfiltered(published.track.id)!.status,
        MarketplaceTrackStatus.published,
      );

      // 4 more distinct reporters bring count to 5 -> auto-hidden.
      for (var i = 2; i <= 5; i++) {
        service.switchActiveUser('reporter-$i');
        await service.reportTrack(
          trackId: published.track.id,
          reason: MarketplaceReportReason.unsafeTraining,
        );
      }

      final hidden = service.getTrackUnfiltered(published.track.id)!;
      expect(hidden.reportCount, 5);
      expect(hidden.status, MarketplaceTrackStatus.hidden);
      expect(await service.listTracks(), isEmpty);

      // Hidden track cannot receive a new version bump by the author.
      service.switchActiveUser('author-1');
      await expectLater(
        service.publishNewVersion(
          trackId: published.track.id,
          title: 'Sneaky Republish',
          trackKind: 'split',
          isRepeatingSplit: true,
          daysPerWeek: 4,
          durationWeeks: 1,
          payloadJson: _validCustomTrack().toJson(),
          exerciseCount: 1,
        ),
        throwsA(isA<MarketplaceException>()),
      );
    });

    test('rejects oversized payload (>256 KB)', () async {
      final hugeNote = 'x' * (270 * 1024);
      final payload = _validCustomTrack().toJson();
      payload['description'] = hugeNote;

      await expectLater(
        service.publishTrack(
          authorDisplayName: 'Alex',
          title: 'Oversized Track',
          trackKind: 'program',
          isRepeatingSplit: false,
          daysPerWeek: 3,
          durationWeeks: 4,
          payloadJson: payload,
          exerciseCount: 1,
        ),
        throwsA(isA<MarketplaceException>()),
      );
    });
  });

  group('MarketplaceRepository', () {
    late AppDatabase db;
    late ProgramRepository programRepo;
    late InMemoryMarketplaceService service;
    late MarketplaceRepository repo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase(NativeDatabase.memory());
      programRepo = ProgramRepository(db);
      service = InMemoryMarketplaceService(initialUserId: 'author-1');
      repo = MarketplaceRepository(
        programRepository: programRepo,
        marketplaceService: service,
        db: db,
        prefsProvider: SharedPreferences.getInstance,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('getPrebuiltCatalog filters 4 programs + 8 splits offline', () async {
      service.isOffline = true;
      final all = await repo.getPrebuiltCatalog();
      expect(all, hasLength(12));

      final splitsOnly = await repo.getPrebuiltCatalog(
        const MarketplaceQuery(trackKind: 'split', setting: 'home', daysPerWeek: 3),
      );
      expect(splitsOnly, isNotEmpty);
      expect(splitsOnly.every((p) => p.isSplit), isTrue);

      final mobilitySearch = await repo.getPrebuiltCatalog(
        const MarketplaceQuery(search: 'Mobility'),
      );
      expect(mobilitySearch.any((p) => p.programId == 'mobility-10min'), isTrue);
    });

    test('publishCustomTrack & publishNewVersion restrict to custom/owner and persist metadata', () async {
      // Bundled track cannot be published.
      await programRepo.enrollBundledTrack('mobility-10min');
      await expectLater(
        repo.publishCustomTrack(
          localProgramId: 'mobility-10min',
          authorDisplayName: 'Alex',
        ),
        throwsA(isA<MarketplaceException>()),
      );

      // Custom track publishes and writes marketplace metadata back to SQLite.
      final custom = await programRepo.saveCustomTrack(
        _validCustomTrack(id: 'my-custom-1', name: 'My Custom Track'),
      );
      final published = await repo.publishCustomTrack(
        localProgramId: custom.programId,
        authorDisplayName: 'Alex',
        tags: const ['hypertrophy'],
      );
      expect(published.localTrack.sourceType, 'custom');
      expect(published.localTrack.marketplaceTrackId, published.remoteResult.track.id);
      expect(published.localTrack.marketplaceVersion, 1);
      expect(published.localTrack.authorUserId, 'author-1');

      final reloaded = await programRepo.getSavedTrackById(custom.programId);
      expect(reloaded?.marketplaceTrackId, published.remoteResult.track.id);
      expect(reloaded?.marketplaceVersion, 1);
      expect(reloaded?.authorUserId, 'author-1');

      // Non-author cannot publish new version.
      service.switchActiveUser('someone-else');
      await expectLater(
        repo.publishNewVersion(
          localProgramId: custom.programId,
          changelog: 'Unauthorized edit',
        ),
        throwsA(isA<MarketplaceException>()),
      );

      // Author can publish v2.
      service.switchActiveUser('author-1');
      await programRepo.saveCustomTrack(
        reloaded!.copyWith(programName: 'My Custom Track v2'),
      );
      final v2 = await repo.publishNewVersion(
        localProgramId: custom.programId,
        changelog: 'Updated name',
      );
      expect(v2.remoteResult.track.latestVersion, 2);
      expect(v2.localTrack.marketplaceVersion, 2);
    });

    test('importMarketplaceTrack validates payload, enrolls offline-first, and updates without losing sessions', () async {
      final invalidDetail = MarketplaceTrackDetail(
        track: MarketplaceTrack(
          id: 'mp-bad',
          authorId: 'u-1',
          authorDisplayName: 'Alex',
          title: 'Broken Plan',
          createdAt: DateTime.utc(2026, 11, 1),
          updatedAt: DateTime.utc(2026, 11, 1),
        ),
        latestVersion: MarketplaceTrackVersion(
          id: 'v-bad',
          trackId: 'mp-bad',
          version: 1,
          payloadJson: const {'programName': 'Broken Plan', 'weeks': []},
          createdAt: DateTime.utc(2026, 11, 1),
        ),
      );
      await expectLater(
        repo.importMarketplaceTrack(invalidDetail),
        throwsA(isA<MarketplaceException>()),
      );
      expect(await programRepo.getSavedTracks(), isEmpty);

      // Author publishes v1.
      final pub = await service.publishTrack(
        authorDisplayName: 'Alex',
        title: 'Community PPL',
        trackKind: 'split',
        isRepeatingSplit: true,
        setting: 'gym',
        daysPerWeek: 4,
        durationWeeks: 1,
        payloadJson: _validCustomTrack(id: 'author-local').toJson(),
        exerciseCount: 1,
      );
      final detailV1 = (await service.getTrackDetail(pub.track.id))!;

      // Importer is offline during import: local import still succeeds.
      service.switchActiveUser('importer-1');
      service.isOffline = true;
      final imported = await repo.importMarketplaceTrack(detailV1);
      expect(imported.programId, 'mp-${pub.track.id}');
      expect(imported.sourceType, 'marketplace');
      expect(imported.marketplaceVersion, 1);

      // Log a workout session on the imported track.
      final workoutRepo = WorkoutRepository(db);
      final sessionId = await workoutRepo.startSession(
        programId: imported.programId,
        weekId: imported.weeks.first.id,
        dayId: imported.weeks.first.days.first.id,
        dayName: imported.weeks.first.days.first.name,
        programName: imported.programName,
        weekTitle: imported.weeks.first.title,
        trackVersion: imported.marketplaceVersion,
      );
      await workoutRepo.finishSession(sessionId);

      // Author comes online and publishes v2.
      service.isOffline = false;
      service.switchActiveUser('author-1');
      await service.publishNewVersion(
        trackId: pub.track.id,
        title: 'Community PPL v2',
        trackKind: 'split',
        isRepeatingSplit: true,
        setting: 'gym',
        daysPerWeek: 4,
        durationWeeks: 1,
        payloadJson: _validCustomTrack(
          id: 'author-local',
          name: 'Community PPL v2',
        ).toJson(),
        exerciseCount: 1,
        changelog: 'v2 improvements',
      );

      // Importer updates local copy cleanly while WorkoutSessions remains intact.
      service.switchActiveUser('importer-1');
      final updated = await repo.updateImportedTrack(imported.programId);
      expect(updated.programId, imported.programId);
      expect(updated.programName, 'Community PPL v2');
      expect(updated.marketplaceVersion, 2);

      final persistedSession = await workoutRepo.getSessionById(sessionId);
      expect(persistedSession, isNotNull);
      expect(persistedSession!.programName, 'Hypertrophy Upper Lower');
      expect(persistedSession.trackVersion, 1);
    });

    test('offline cache fallback and local report hiding', () async {
      final pub1 = await service.publishTrack(
        authorDisplayName: 'Alex',
        title: 'Cached Track A',
        trackKind: 'program',
        isRepeatingSplit: false,
        daysPerWeek: 3,
        durationWeeks: 4,
        payloadJson: _validCustomTrack().toJson(),
        exerciseCount: 1,
      );
      final pub2 = await service.publishTrack(
        authorDisplayName: 'Alex',
        title: 'Cached Track B',
        trackKind: 'split',
        isRepeatingSplit: true,
        daysPerWeek: 4,
        durationWeeks: 1,
        payloadJson: _validCustomTrack().toJson(),
        exerciseCount: 1,
      );

      // Online fetch populates MarketplaceCache.
      final onlineFeed = await repo.listCommunityTracks();
      expect(onlineFeed.isFromCache, isFalse);
      expect(onlineFeed.tracks, hasLength(2));
      final onlineDetail = await repo.getTrackDetail(pub1.track.id);
      expect(onlineDetail.detail, isNotNull);
      expect(onlineDetail.isFromCache, isFalse);

      // Offline read serves cached tracks and detail.
      service.isOffline = true;
      final cachedFeed = await repo.listCommunityTracks();
      expect(cachedFeed.isFromCache, isTrue);
      expect(cachedFeed.tracks, hasLength(2));
      expect(cachedFeed.errorMessage, isNotNull);

      final cachedFiltered = await repo.listCommunityTracks(
        const MarketplaceQuery(trackKind: 'split'),
      );
      expect(cachedFiltered.isFromCache, isTrue);
      expect(cachedFiltered.tracks.map((t) => t.id), [pub2.track.id]);

      final cachedDetail = await repo.getTrackDetail(pub1.track.id);
      expect(cachedDetail.isFromCache, isTrue);
      expect(cachedDetail.detail?.track.title, 'Cached Track A');

      // Reporting hides the reported track locally right away.
      service.isOffline = false;
      service.switchActiveUser('reporter-1');
      await repo.reportTrack(
        trackId: pub1.track.id,
        reason: MarketplaceReportReason.spam,
      );
      final afterReport = await repo.listCommunityTracks();
      expect(afterReport.tracks.map((t) => t.id), [pub2.track.id]);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getStringList(MarketplaceRepository.reportedTrackIdsPrefKey),
        contains(pub1.track.id),
      );
      expect(
        jsonDecode(
          (await db.select(db.marketplaceCache).get()).first.jsonData,
        ),
        isNotNull,
      );
    });
  });
}
