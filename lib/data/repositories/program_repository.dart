import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../models/library_model.dart';
import '../models/program_model.dart';

class ProgramRepository {
  final AppDatabase db;

  ProgramRepository(this.db);

  static const defaultProgramId = 'ffts-4week';
  static const legacyReconciliationDoneKey =
      'legacy_program_reconciliation_done_v1';

  /// Bundled workout tracks, keyed by programId.
  static const bundledProgramAssets = {
    defaultProgramId: 'assets/programs/program_full.json',
    'mobility-10min': 'assets/programs/mobility_10min.json',
    'badminton-mobility-strength-12wk':
        'assets/programs/badminton_mobility_strength.json',
    'endurance-run-8wk': 'assets/programs/endurance_run_8wk.json',
  };

  /// Gym and home training splits. Kept apart from [bundledProgramAssets] so
  /// prebuilt programs and splits can be browsed in their respective sections.
  static const bundledSplitAssets = {
    'split-gym-full-3': 'assets/programs/split_gym_full_3.json',
    'split-gym-ul-4': 'assets/programs/split_gym_ul_4.json',
    'split-gym-hybrid-5': 'assets/programs/split_gym_hybrid_5.json',
    'split-gym-ppl-6': 'assets/programs/split_gym_ppl_6.json',
    'split-home-full-3': 'assets/programs/split_home_full_3.json',
    'split-home-ul-4': 'assets/programs/split_home_ul_4.json',
    'split-home-ppl-6': 'assets/programs/split_home_ppl_6.json',
    'split-home-bodyweight-3': 'assets/programs/split_home_bodyweight_3.json',
  };

  static bool isKnownBundledId(String programId) =>
      bundledProgramAssets.containsKey(programId) ||
      bundledSplitAssets.containsKey(programId);

  /// Read-only asset load for browsing prebuilt catalog items without writing
  /// to SQLite. Returns `null` if [programId] is not a bundled asset.
  Future<ProgramModel?> loadBundledAssetById(String programId) async {
    final assetPath =
        bundledProgramAssets[programId] ?? bundledSplitAssets[programId];
    if (assetPath == null) return null;
    final jsonString = await rootBundle.loadString(assetPath);
    final bundledJson = jsonDecode(jsonString) as Map<String, dynamic>;
    final parsed = ProgramModel.fromJson(bundledJson);
    final isSplitAsset = bundledSplitAssets.containsKey(programId);
    return parsed.copyWith(
      sourceType: 'bundled',
      trackKind: isSplitAsset ? 'split' : 'program',
      isRepeatingSplit: false,
      localVersion: 1,
    );
  }

  /// Read-only list of the 4 bundled programs for catalog browsing.
  Future<List<ProgramModel>> getBundledCatalogPrograms() async {
    final items = await Future.wait(
      bundledProgramAssets.keys.map(loadBundledAssetById),
    );
    return items.whereType<ProgramModel>().toList();
  }

  /// Read-only list of the 8 bundled splits for catalog browsing.
  Future<List<ProgramModel>> getBundledCatalogSplits() async {
    final items = await Future.wait(
      bundledSplitAssets.keys.map(loadBundledAssetById),
    );
    return items.whereType<ProgramModel>().toList();
  }

  /// Explicitly enrolls a bundled program or split into SQLite `programs`.
  Future<ProgramModel> enrollBundledTrack(String programId) async {
    final assetPath =
        bundledProgramAssets[programId] ?? bundledSplitAssets[programId];
    if (assetPath == null) {
      throw ArgumentError.value(
        programId,
        'programId',
        'Unknown bundled track id',
      );
    }
    final jsonString = await rootBundle.loadString(assetPath);
    final bundledJson = jsonDecode(jsonString) as Map<String, dynamic>;
    final isSplitAsset = bundledSplitAssets.containsKey(programId);
    final parsed = ProgramModel.fromJson(bundledJson).copyWith(
      sourceType: 'bundled',
      trackKind: isSplitAsset ? 'split' : 'program',
      isRepeatingSplit: false,
      localVersion: 1,
    );
    await saveProgram(parsed, jsonString, isEnrolled: true);
    return parsed;
  }

  /// Load the complete bundled program and upgrade an older cached week-one copy.
  Future<ProgramModel> loadDefaultProgram() =>
      loadBundledProgram(defaultProgramId);

  /// Load a bundled track by programId (falling back to the default) and
  /// refresh its cached copy in SQLite.
  Future<ProgramModel> loadBundledProgram(String programId) async {
    final assetPath =
        bundledProgramAssets[programId] ??
        bundledSplitAssets[programId] ??
        bundledProgramAssets[defaultProgramId]!;
    final resolvedId = isKnownBundledId(programId)
        ? programId
        : defaultProgramId;
    final jsonString = await rootBundle.loadString(assetPath);
    final bundledJson = jsonDecode(jsonString) as Map<String, dynamic>;
    final isSplitAsset = bundledSplitAssets.containsKey(resolvedId);
    final bundledProgram = ProgramModel.fromJson(bundledJson).copyWith(
      sourceType: 'bundled',
      trackKind: isSplitAsset ? 'split' : 'program',
      isRepeatingSplit: false,
      localVersion: 1,
    );
    await saveProgram(bundledProgram, jsonString, isEnrolled: true);
    return bundledProgram;
  }

  /// Every bundled track, in the order they are listed in the switcher.
  Future<List<ProgramModel>> loadBundledPrograms() =>
      Future.wait(bundledProgramAssets.keys.map(loadBundledProgram));

  /// Every bundled gym and home split, in browsing order.
  Future<List<ProgramModel>> loadBundledSplits() =>
      Future.wait(bundledSplitAssets.keys.map(loadBundledProgram));

  /// Save or update a program in SQLite, persisting both Drift columns and
  /// matching JSON metadata fields.
  Future<void> saveProgram(
    ProgramModel program,
    String rawJson, {
    bool isEnrolled = true,
  }) async {
    final isBundled = isKnownBundledId(program.programId);
    final isBundledSplit = bundledSplitAssets.containsKey(program.programId);
    final effectiveTrackKind =
        program.trackKind ??
        ((program.isSplit || isBundledSplit) ? 'split' : 'program');
    final effectiveSourceType =
        program.sourceType ?? (isBundled ? 'bundled' : 'custom');
    final effectiveIsRepeatingSplit =
        isBundledSplit ? false : program.isRepeatingSplit;

    String normalizedJson;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map<String, dynamic>) {
        decoded['programName'] = program.programName;
        decoded['sourceNote'] = program.sourceNote;
        decoded['trackKind'] = effectiveTrackKind;
        decoded['isRepeatingSplit'] = effectiveIsRepeatingSplit;
        decoded['sourceType'] = effectiveSourceType;
        decoded['localVersion'] = program.localVersion;
        decoded['sourceTrackId'] = program.sourceTrackId;
        decoded['marketplaceTrackId'] = program.marketplaceTrackId;
        decoded['marketplaceVersion'] = program.marketplaceVersion;
        decoded['authorUserId'] = program.authorUserId;
        normalizedJson = jsonEncode(decoded);
      } else {
        normalizedJson = jsonEncode(
          program
              .copyWith(
                trackKind: effectiveTrackKind,
                isRepeatingSplit: effectiveIsRepeatingSplit,
                sourceType: effectiveSourceType,
              )
              .toJson(),
        );
      }
    } catch (_) {
      normalizedJson = rawJson;
    }

    final existing = await (db.select(
      db.programs,
    )..where((p) => p.id.equals(program.programId))).getSingleOrNull();
    final now = DateTime.now();

    await db
        .into(db.programs)
        .insertOnConflictUpdate(
          ProgramsCompanion.insert(
            id: program.programId,
            name: program.programName,
            sourceNote: Value(program.sourceNote),
            jsonData: normalizedJson,
            createdAt: Value(existing?.createdAt ?? now),
            sourceType: Value(effectiveSourceType),
            trackKind: Value(effectiveTrackKind),
            isRepeatingSplit: Value(effectiveIsRepeatingSplit),
            isEnrolled: Value(isEnrolled),
            localVersion: Value(program.localVersion),
            sourceTrackId: Value(program.sourceTrackId),
            marketplaceTrackId: Value(program.marketplaceTrackId),
            marketplaceVersion: Value(program.marketplaceVersion),
            authorUserId: Value(program.authorUserId),
            updatedAt: Value(now),
          ),
        );
  }

  /// Fetch all enrolled/saved tracks from SQLite without auto-seeding bundled
  /// assets, merging Drift column metadata onto the deserialized model.
  Future<List<ProgramModel>> getSavedTracks() async {
    final rows =
        await (db.select(db.programs)
              ..where((p) => p.isEnrolled.equals(true))
              ..orderBy([(p) => OrderingTerm.asc(p.createdAt)]))
            .get();
    return rows.map(_mergeRowToModel).toList();
  }

  /// Fetch a single enrolled/saved track by ID, or `null` if absent.
  Future<ProgramModel?> getSavedTrackById(String id) async {
    final row =
        await (db.select(db.programs)
              ..where((p) => p.id.equals(id) & p.isEnrolled.equals(true)))
            .getSingleOrNull();
    if (row == null) return null;
    return _mergeRowToModel(row);
  }

  /// Save or update a custom track. Increments [localVersion] on updates when
  /// [bumpVersionIfExists] is true.
  Future<ProgramModel> saveCustomTrack(
    ProgramModel track, {
    bool bumpVersionIfExists = true,
  }) async {
    final errors = track.validateTrack();
    if (errors.isNotEmpty) {
      throw ArgumentError(errors.join('; '));
    }
    final existing = await getProgramById(track.programId);
    final nextVersion = (existing != null && bumpVersionIfExists)
        ? existing.localVersion + 1
        : track.localVersion;
    final effectiveKind =
        (track.isRepeatingSplit || track.isSplit) ? 'split' : 'program';
    final saved = track.copyWith(
      sourceType: 'custom',
      trackKind: effectiveKind,
      category: effectiveKind == 'split' ? 'split' : track.category,
      localVersion: nextVersion,
    );
    await saveProgram(saved, jsonEncode(saved.toJson()), isEnrolled: true);
    return saved;
  }

  /// Clone any track (bundled, custom, or marketplace) into a fresh local
  /// custom track and save it.
  Future<ProgramModel> cloneTrackToCustom(
    ProgramModel source, {
    required String newProgramId,
    required String newName,
    bool? isRepeatingSplit,
    LibraryModel? library,
  }) async {
    final cloned = source.cloneAsCustom(
      newProgramId: newProgramId,
      newName: newName,
      isRepeatingSplit: isRepeatingSplit,
      library: library,
    );
    return saveCustomTrack(cloned, bumpVersionIfExists: false);
  }

  /// Validate and save an imported Marketplace track into local saved tracks.
  Future<ProgramModel> saveMarketplaceTrack(
    ProgramModel track, {
    required String marketplaceTrackId,
    required int marketplaceVersion,
    String? authorUserId,
  }) async {
    final errors = track.validateTrack();
    if (errors.isNotEmpty) {
      throw ArgumentError(errors.join('; '));
    }
    final effectiveKind =
        (track.isRepeatingSplit || track.isSplit) ? 'split' : 'program';
    final saved = track.copyWith(
      sourceType: 'marketplace',
      trackKind: effectiveKind,
      category: effectiveKind == 'split' ? 'split' : track.category,
      marketplaceTrackId: marketplaceTrackId,
      marketplaceVersion: marketplaceVersion,
      authorUserId: authorUserId,
      localVersion: marketplaceVersion,
    );
    await saveProgram(saved, jsonEncode(saved.toJson()), isEnrolled: true);
    return saved;
  }

  /// Delete a saved track from `programs`. Does not alter `workout_sessions`
  /// or `exercise_logs`, preserving workout history intact.
  Future<void> deleteSavedTrack(String programId) async {
    await (db.delete(db.programs)..where((p) => p.id.equals(programId))).go();
  }

  /// One-time sentinel-gated reconciliation for users upgrading from v<=7 or
  /// restoring a pre-v8 backup where `selected_program_id` was not persisted.
  /// Never auto-enrolls on fresh installs and never re-enrolls after deletion
  /// once [legacyReconciliationDoneKey] is `true`.
  Future<String?> reconcileLegacyInstallIfNeeded(
    SharedPreferences prefs, {
    String selectedProgramKey = 'selected_program_id',
  }) async {
    if (prefs.getBool(legacyReconciliationDoneKey) ?? false) {
      return prefs.getString(selectedProgramKey);
    }

    final existingPref = prefs.getString(selectedProgramKey);
    if (existingPref != null && existingPref.isNotEmpty) {
      final saved = await getSavedTrackById(existingPref);
      if (saved != null) {
        await prefs.setBool(legacyReconciliationDoneKey, true);
        return existingPref;
      }
      if (isKnownBundledId(existingPref)) {
        await enrollBundledTrack(existingPref);
        await prefs.setBool(legacyReconciliationDoneKey, true);
        return existingPref;
      }
    }

    final savedTracks = await getSavedTracks();
    if (savedTracks.isNotEmpty) {
      final chosenId = savedTracks.any((t) => t.programId == defaultProgramId)
          ? defaultProgramId
          : savedTracks.first.programId;
      await prefs.setString(selectedProgramKey, chosenId);
      await prefs.setBool(legacyReconciliationDoneKey, true);
      return chosenId;
    }

    final sessions = await (db.select(
      db.workoutSessions,
    )..orderBy([(s) => OrderingTerm.desc(s.startedAt)])).get();
    for (final session in sessions) {
      if (isKnownBundledId(session.programId)) {
        await enrollBundledTrack(session.programId);
        await prefs.setString(selectedProgramKey, session.programId);
        await prefs.setBool(legacyReconciliationDoneKey, true);
        return session.programId;
      }
    }

    if (existingPref != null) {
      await prefs.remove(selectedProgramKey);
    }
    await prefs.setBool(legacyReconciliationDoneKey, true);
    return null;
  }

  /// Fetch all programs from database
  Future<List<ProgramModel>> getAllPrograms() async {
    final rows = await db.select(db.programs).get();
    return rows.map(_mergeRowToModel).toList();
  }

  /// Fetch program by ID
  Future<ProgramModel?> getProgramById(String id) async {
    final row = await (db.select(
      db.programs,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    return _mergeRowToModel(row);
  }

  ProgramModel _mergeRowToModel(Program row) {
    final jsonMap = jsonDecode(row.jsonData) as Map<String, dynamic>;
    final parsed = ProgramModel.fromJson(jsonMap);
    final isBundledSplit = bundledSplitAssets.containsKey(row.id);
    return parsed.copyWith(
      programName: row.name,
      sourceNote: row.sourceNote ?? parsed.sourceNote,
      sourceType: row.sourceType,
      trackKind: row.trackKind,
      isRepeatingSplit: isBundledSplit ? false : row.isRepeatingSplit,
      localVersion: row.localVersion,
      sourceTrackId: row.sourceTrackId ?? parsed.sourceTrackId,
      marketplaceTrackId: row.marketplaceTrackId,
      marketplaceVersion: row.marketplaceVersion,
      authorUserId: row.authorUserId,
    );
  }
}
