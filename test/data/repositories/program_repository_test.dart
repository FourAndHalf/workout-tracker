import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:fitness_tracker/data/database/app_database.dart';
import 'package:fitness_tracker/data/models/program_model.dart';
import 'package:fitness_tracker/data/repositories/program_repository.dart';
import 'package:fitness_tracker/data/repositories/workout_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProgramModel _sampleCustomTrack({
  String id = 'custom-1',
  String name = 'Custom Push Pull',
  bool isRepeatingSplit = true,
}) {
  return ProgramModel(
    schemaVersion: 1,
    programId: id,
    programName: name,
    isRepeatingSplit: isRepeatingSplit,
    weeks: [
      WeekModel(
        number: 1,
        id: '${id}_w1',
        title: 'Week 1',
        days: [
          DayModel(
            id: '${id}_d1',
            name: 'Push',
            order: 1,
            blocks: [
              BlockModel(
                id: '${id}_b1',
                name: 'Bench',
                type: 'straight',
                targetSets: 3,
                restSeconds: 90,
                exercises: [
                  ExerciseModel(
                    id: '${id}_e1',
                    order: 1,
                    name: 'Bench Press',
                    targetSets: 3,
                    repScheme: [8, 10],
                    logMode: 'weightReps',
                    libraryId: 'Barbell_Bench_Press_-_Medium_Grip',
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

  late AppDatabase db;
  late ProgramRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    repo = ProgramRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('fresh database has zero enrolled tracks without auto-seeding', () async {
    expect(await repo.getSavedTracks(), isEmpty);
    expect(await repo.getSavedTrackById('ffts-4week'), isNull);
    expect(await db.select(db.programs).get(), isEmpty);
  });

  test(
    'catalog browsing is read-only while enrollBundledTrack persists explicitly',
    () async {
      final catalogPrograms = await repo.getBundledCatalogPrograms();
      final catalogSplits = await repo.getBundledCatalogSplits();
      final singleAsset = await repo.loadBundledAssetById('mobility-10min');

      expect(
        catalogPrograms.map((p) => p.programId),
        ProgramRepository.bundledProgramAssets.keys,
      );
      expect(
        catalogSplits.map((p) => p.programId),
        ProgramRepository.bundledSplitAssets.keys,
      );
      expect(singleAsset?.programId, 'mobility-10min');
      expect(await repo.loadBundledAssetById('does-not-exist'), isNull);
      // Browsing never writes rows into SQLite.
      expect(await repo.getSavedTracks(), isEmpty);
      expect(await db.select(db.programs).get(), isEmpty);

      for (final split in catalogSplits) {
        expect(split.trackKind, 'split');
        expect(split.isRepeatingSplit, isFalse);
      }

      final enrolled = await repo.enrollBundledTrack('split-gym-full-3');
      expect(enrolled.sourceType, 'bundled');
      expect(enrolled.trackKind, 'split');
      expect(enrolled.isRepeatingSplit, isFalse);

      final saved = await repo.getSavedTracks();
      expect(saved.map((p) => p.programId), ['split-gym-full-3']);

      await expectLater(
        () => repo.enrollBundledTrack('unknown-id'),
        throwsArgumentError,
      );
    },
  );

  test(
    'getSavedTracks filters isEnrolled and merges Drift columns onto parsed JSON',
    () async {
      final track = _sampleCustomTrack(id: 'col-merge-1', name: 'JSON Name');
      final rawJsonMissingMetadata = jsonEncode({
        'schemaVersion': 1,
        'programId': 'col-merge-1',
        'programName': 'JSON Name',
        'weeks': track.weeks.map((w) => w.toJson()).toList(),
      });

      await db
          .into(db.programs)
          .insert(
            ProgramsCompanion.insert(
              id: 'col-merge-1',
              name: 'Column Name Override',
              jsonData: rawJsonMissingMetadata,
              sourceType: const Value('marketplace'),
              trackKind: const Value('split'),
              isRepeatingSplit: const Value(true),
              isEnrolled: const Value(true),
              localVersion: const Value(5),
              sourceTrackId: const Value('origin-1'),
              marketplaceTrackId: const Value('mp-uuid-1'),
              marketplaceVersion: const Value(3),
              authorUserId: const Value('author-1'),
            ),
          );
      await db
          .into(db.programs)
          .insert(
            ProgramsCompanion.insert(
              id: 'hidden-unenrolled',
              name: 'Unenrolled',
              jsonData: rawJsonMissingMetadata,
              isEnrolled: const Value(false),
            ),
          );

      final saved = await repo.getSavedTracks();
      expect(saved, hasLength(1));
      final loaded = saved.single;
      expect(loaded.programName, 'Column Name Override');
      expect(loaded.sourceType, 'marketplace');
      expect(loaded.trackKind, 'split');
      expect(loaded.isRepeatingSplit, isTrue);
      expect(loaded.localVersion, 5);
      expect(loaded.sourceTrackId, 'origin-1');
      expect(loaded.marketplaceTrackId, 'mp-uuid-1');
      expect(loaded.marketplaceVersion, 3);
      expect(loaded.authorUserId, 'author-1');
      expect(await repo.getSavedTrackById('hidden-unenrolled'), isNull);
    },
  );

  test(
    'custom and marketplace CRUD, clone, and delete preserve WorkoutSessions',
    () async {
      final custom = await repo.saveCustomTrack(
        _sampleCustomTrack(id: 'my-track', name: 'My Track'),
      );
      expect(custom.localVersion, 1);
      expect(custom.sourceType, 'custom');
      expect(custom.trackKind, 'split');
      expect(custom.isRepeatingSplit, isTrue);

      final updated = await repo.saveCustomTrack(
        custom.copyWith(programName: 'My Track v2'),
      );
      expect(updated.localVersion, 2);
      expect(
        (await repo.getSavedTrackById('my-track'))?.programName,
        'My Track v2',
      );

      final cloned = await repo.cloneTrackToCustom(
        updated,
        newProgramId: 'cloned-track',
        newName: 'Cloned Track',
        isRepeatingSplit: false,
      );
      expect(cloned.programId, 'cloned-track');
      expect(cloned.sourceTrackId, 'my-track');
      expect(cloned.localVersion, 1);
      expect(cloned.isRepeatingSplit, isFalse);

      final imported = await repo.saveMarketplaceTrack(
        _sampleCustomTrack(id: 'mp-local-1', name: 'Community PPL'),
        marketplaceTrackId: 'mp-remote-1',
        marketplaceVersion: 4,
        authorUserId: 'author-99',
      );
      expect(imported.sourceType, 'marketplace');
      expect(imported.marketplaceTrackId, 'mp-remote-1');
      expect(imported.marketplaceVersion, 4);
      expect(imported.authorUserId, 'author-99');

      // Invalid marketplace payload is rejected.
      await expectLater(
        () => repo.saveMarketplaceTrack(
          ProgramModel(
            schemaVersion: 1,
            programId: 'bad',
            programName: '',
            weeks: const [],
          ),
          marketplaceTrackId: 'mp-bad',
          marketplaceVersion: 1,
        ),
        throwsArgumentError,
      );

      final workoutRepo = WorkoutRepository(db);
      final sessionId = await workoutRepo.startSession(
        programId: 'my-track',
        weekId: 'my-track_w1',
        dayId: 'my-track_d1',
        dayName: 'Push',
        programName: 'My Track v2',
        weekTitle: 'Week 1',
        trackVersion: 2,
      );
      await workoutRepo.finishSession(sessionId);

      await repo.deleteSavedTrack('my-track');
      expect(await repo.getSavedTrackById('my-track'), isNull);

      final persistedSession = await workoutRepo.getSessionById(sessionId);
      expect(persistedSession, isNotNull);
      expect(persistedSession!.programName, 'My Track v2');
      expect(persistedSession.trackVersion, 2);
    },
  );

  group('reconcileLegacyInstallIfNeeded', () {
    test('fresh user gets null and sets sentinel without auto-enrolling', () async {
      final prefs = await SharedPreferences.getInstance();
      final selected = await repo.reconcileLegacyInstallIfNeeded(prefs);

      expect(selected, isNull);
      expect(prefs.getString('selected_program_id'), isNull);
      expect(
        prefs.getBool(ProgramRepository.legacyReconciliationDoneKey),
        isTrue,
      );
      expect(await repo.getSavedTracks(), isEmpty);
    });

    test(
      'restores selected_program_id from existing Programs rows when unset',
      () async {
        await repo.saveCustomTrack(
          _sampleCustomTrack(id: 'existing-custom', name: 'Existing Custom'),
        );
        final prefs = await SharedPreferences.getInstance();

        final selected = await repo.reconcileLegacyInstallIfNeeded(prefs);
        expect(selected, 'existing-custom');
        expect(prefs.getString('selected_program_id'), 'existing-custom');
        expect(
          prefs.getBool(ProgramRepository.legacyReconciliationDoneKey),
          isTrue,
        );
      },
    );

    test(
      'hydrates known bundled track from historical session without falling back for unknown IDs',
      () async {
        final workoutRepo = WorkoutRepository(db);
        final s1 = await workoutRepo.startSession(
          programId: 'split-gym-full-3',
          weekId: 'w1',
          dayId: 'd1',
          dayName: 'Day A',
        );
        await workoutRepo.finishSession(s1);

        final prefs = await SharedPreferences.getInstance();
        final selected = await repo.reconcileLegacyInstallIfNeeded(prefs);
        expect(selected, 'split-gym-full-3');
        expect(
          (await repo.getSavedTrackById('split-gym-full-3'))?.isRepeatingSplit,
          isFalse,
        );
      },
    );

    test(
      'does not fall back to defaultProgramId for unknown custom session IDs',
      () async {
        final workoutRepo = WorkoutRepository(db);
        final s1 = await workoutRepo.startSession(
          programId: 'deleted-custom-99',
          weekId: 'w1',
          dayId: 'd1',
          dayName: 'Day A',
        );
        await workoutRepo.finishSession(s1);

        final prefs = await SharedPreferences.getInstance();
        final selected = await repo.reconcileLegacyInstallIfNeeded(prefs);
        expect(selected, isNull);
        expect(await repo.getSavedTracks(), isEmpty);
      },
    );

    test(
      'sentinel prevents re-enrollment after user deletes their last track',
      () async {
        await repo.enrollBundledTrack('ffts-4week');
        final prefs = await SharedPreferences.getInstance();
        expect(await repo.reconcileLegacyInstallIfNeeded(prefs), 'ffts-4week');

        await repo.deleteSavedTrack('ffts-4week');
        await prefs.remove('selected_program_id');

        final nextLaunch = await repo.reconcileLegacyInstallIfNeeded(prefs);
        expect(nextLaunch, isNull);
        expect(await repo.getSavedTracks(), isEmpty);
      },
    );
  });

  test('mobility track is ten 60-second timed blocks in one day', () async {
    final program = await repo.loadBundledAssetById('mobility-10min');

    expect(program, isNotNull);
    expect(program!.programName, 'Daily Mobility');
    expect(program.weeks, hasLength(1));
    final day = program.weeks.single.days.single;
    expect(day.blocks, hasLength(10));
    for (final block in day.blocks) {
      final exercise = block.exercises.single;
      expect(exercise.logMode, 'time');
      expect(exercise.repScheme, [60]);
    }
    expect(day.blocks.first.name, 'Deep Squat Hold');
    expect(day.blocks.last.name, 'Shoulder Mobility');
  });

  test('badminton track parses with only supported log modes', () async {
    final program = await repo.loadBundledAssetById(
      'badminton-mobility-strength-12wk',
    );

    expect(program, isNotNull);
    expect(program!.weeks, hasLength(12));
    final exercises = program.weeks
        .expand((w) => w.days)
        .expand((d) => d.blocks)
        .expand((b) => b.exercises)
        .toList();
    expect(exercises, isNotEmpty);
    expect(exercises.map((e) => e.logMode).toSet(), {'repsOnly', 'time'});
    expect(exercises.where((e) => e.repScheme == null), isEmpty);
  });
}
