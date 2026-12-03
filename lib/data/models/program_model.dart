import 'library_model.dart';

int? _asInt(dynamic value) => (value as num?)?.toInt();

/// Hard sets per week for one muscle group in a training split.
class WeeklySets {
  /// Sets where the muscle is the main driver.
  final int direct;

  /// Sets where it only assists (pressing for triceps, rows for biceps).
  final int indirect;

  /// Hard-set equivalent: direct plus a share of the indirect sets.
  final double effective;

  const WeeklySets({
    required this.direct,
    required this.indirect,
    required this.effective,
  });

  factory WeeklySets.fromJson(Map<String, dynamic> json) => WeeklySets(
    direct: _asInt(json['direct']) ?? 0,
    indirect: _asInt(json['indirect']) ?? 0,
    effective: (json['effective'] as num?)?.toDouble() ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'direct': direct,
    'indirect': indirect,
    'effective': effective,
  };
}

class ProgramModel {
  final int schemaVersion;
  final String programId;
  final String programName;
  final String? sourceNote;

  /// `split` for the gym/home splits browsed from Explore/Catalog; null for the
  /// original tracks.
  final String? category;

  /// `'program'` or `'split'`.
  final String? trackKind;

  /// True for custom/imported single-week repeating splits that cycle forever.
  final bool isRepeatingSplit;

  /// `'bundled'`, `'custom'`, or `'marketplace'`.
  final String? sourceType;

  /// Local edit version (starts at 1, incremented on custom edits).
  final int localVersion;

  /// Original programId if cloned/remixed from another track.
  final String? sourceTrackId;

  /// Remote marketplace track UUID if published or imported from Marketplace.
  final String? marketplaceTrackId;

  /// Remote marketplace version number at publish/import time.
  final int? marketplaceVersion;

  /// Author's Supabase user ID if published or imported with attribution.
  final String? authorUserId;

  /// `gym`, `home`, or `both`.
  final String? setting;
  final String? level;
  final int? daysPerWeek;
  final String? schedule;
  final String? description;

  /// Weekly hard sets per muscle-group id, for splits.
  final Map<String, WeeklySets> weeklySets;
  final Map<String, String>? logModes;
  final Map<String, String>? blockTypes;
  final List<WeekModel> weeks;
  final BonusDayModel? bonusDay;
  final List<String> openItems;

  static const validLogModes = {
    'weightReps',
    'repsOnly',
    'time',
    'distance',
    'cumulative',
    'failure',
  };

  ProgramModel({
    required this.schemaVersion,
    required this.programId,
    required this.programName,
    this.sourceNote,
    this.category,
    this.trackKind,
    this.isRepeatingSplit = false,
    this.sourceType,
    this.localVersion = 1,
    this.sourceTrackId,
    this.marketplaceTrackId,
    this.marketplaceVersion,
    this.authorUserId,
    this.setting,
    this.level,
    this.daysPerWeek,
    this.schedule,
    this.description,
    this.weeklySets = const {},
    this.logModes,
    this.blockTypes,
    required this.weeks,
    this.bonusDay,
    this.openItems = const [],
  });

  bool get isSplit => category == 'split' || trackKind == 'split';

  factory ProgramModel.fromJson(Map<String, dynamic> json) {
    return ProgramModel(
      schemaVersion: _asInt(json['schemaVersion']) ?? 1,
      programId: json['programId'] as String,
      programName: json['programName'] as String,
      sourceNote: json['sourceNote'] as String?,
      category: json['category'] as String?,
      trackKind: json['trackKind'] as String?,
      isRepeatingSplit: json['isRepeatingSplit'] as bool? ?? false,
      sourceType: json['sourceType'] as String?,
      localVersion: _asInt(json['localVersion']) ?? 1,
      sourceTrackId: json['sourceTrackId'] as String?,
      marketplaceTrackId: json['marketplaceTrackId'] as String?,
      marketplaceVersion: _asInt(json['marketplaceVersion']),
      authorUserId: json['authorUserId'] as String?,
      setting: json['setting'] as String?,
      level: json['level'] as String?,
      daysPerWeek: _asInt(json['daysPerWeek']),
      schedule: json['schedule'] as String?,
      description: json['description'] as String?,
      weeklySets:
          (json['weeklySets'] as Map<String, dynamic>?)?.map(
            (k, v) =>
                MapEntry(k, WeeklySets.fromJson(v as Map<String, dynamic>)),
          ) ??
          const {},
      logModes: (json['logModes'] as Map<String, dynamic>?)?.map(
        (k, v) => MapEntry(k, v.toString()),
      ),
      blockTypes: (json['blockTypes'] as Map<String, dynamic>?)?.map(
        (k, v) => MapEntry(k, v.toString()),
      ),
      weeks:
          (json['weeks'] as List<dynamic>?)
              ?.map((w) => WeekModel.fromJson(w as Map<String, dynamic>))
              .toList() ??
          [],
      bonusDay: json['bonusDay'] == null
          ? null
          : BonusDayModel.fromJson(json['bonusDay'] as Map<String, dynamic>),
      openItems:
          (json['openItems'] as List<dynamic>?)
              ?.map((item) => item.toString())
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'schemaVersion': schemaVersion,
      'programId': programId,
      'programName': programName,
      'sourceNote': sourceNote,
      'category': category,
      'trackKind': trackKind,
      'isRepeatingSplit': isRepeatingSplit,
      'sourceType': sourceType,
      'localVersion': localVersion,
      'sourceTrackId': sourceTrackId,
      'marketplaceTrackId': marketplaceTrackId,
      'marketplaceVersion': marketplaceVersion,
      'authorUserId': authorUserId,
      'setting': setting,
      'level': level,
      'daysPerWeek': daysPerWeek,
      'schedule': schedule,
      'description': description,
      'weeklySets': weeklySets.map((k, v) => MapEntry(k, v.toJson())),
      'logModes': logModes,
      'blockTypes': blockTypes,
      'weeks': weeks.map((w) => w.toJson()).toList(),
      'bonusDay': bonusDay?.toJson(),
      'openItems': openItems,
    };
  }

  ProgramModel copyWith({
    int? schemaVersion,
    String? programId,
    String? programName,
    String? sourceNote,
    String? category,
    String? trackKind,
    bool? isRepeatingSplit,
    String? sourceType,
    int? localVersion,
    String? sourceTrackId,
    String? marketplaceTrackId,
    int? marketplaceVersion,
    String? authorUserId,
    String? setting,
    String? level,
    int? daysPerWeek,
    String? schedule,
    String? description,
    Map<String, WeeklySets>? weeklySets,
    Map<String, String>? logModes,
    Map<String, String>? blockTypes,
    List<WeekModel>? weeks,
    BonusDayModel? bonusDay,
    List<String>? openItems,
    bool clearMarketplace = false,
    bool clearSourceTrackId = false,
  }) {
    return ProgramModel(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      programId: programId ?? this.programId,
      programName: programName ?? this.programName,
      sourceNote: sourceNote ?? this.sourceNote,
      category: category ?? this.category,
      trackKind: trackKind ?? this.trackKind,
      isRepeatingSplit: isRepeatingSplit ?? this.isRepeatingSplit,
      sourceType: sourceType ?? this.sourceType,
      localVersion: localVersion ?? this.localVersion,
      sourceTrackId: clearSourceTrackId
          ? null
          : (sourceTrackId ?? this.sourceTrackId),
      marketplaceTrackId: clearMarketplace
          ? null
          : (marketplaceTrackId ?? this.marketplaceTrackId),
      marketplaceVersion: clearMarketplace
          ? null
          : (marketplaceVersion ?? this.marketplaceVersion),
      authorUserId: clearMarketplace
          ? null
          : (authorUserId ?? this.authorUserId),
      setting: setting ?? this.setting,
      level: level ?? this.level,
      daysPerWeek: daysPerWeek ?? this.daysPerWeek,
      schedule: schedule ?? this.schedule,
      description: description ?? this.description,
      weeklySets: weeklySets ?? this.weeklySets,
      logModes: logModes ?? this.logModes,
      blockTypes: blockTypes ?? this.blockTypes,
      weeks: weeks ?? this.weeks,
      bonusDay: bonusDay ?? this.bonusDay,
      openItems: openItems ?? this.openItems,
    );
  }

  /// Deep-copies this track into a fresh editable custom track with unique
  /// instance IDs on every week, day, block, and exercise.
  ProgramModel cloneAsCustom({
    required String newProgramId,
    required String newName,
    bool? isRepeatingSplit,
    LibraryModel? library,
  }) {
    final effectiveRepeating = isRepeatingSplit ?? this.isRepeatingSplit;
    final effectiveTrackKind = effectiveRepeating
        ? 'split'
        : (trackKind ?? (isSplit ? 'split' : 'program'));
    final effectiveCategory = effectiveTrackKind == 'split' ? 'split' : category;

    final clonedWeeks = <WeekModel>[];
    for (var wi = 0; wi < weeks.length; wi++) {
      final week = weeks[wi];
      final weekId = '${newProgramId}_w${wi + 1}';
      final clonedDays = <DayModel>[];
      for (var di = 0; di < week.days.length; di++) {
        final day = week.days[di];
        final dayId = '${weekId}_d${di + 1}';
        final clonedBlocks = <BlockModel>[];
        for (var bi = 0; bi < day.blocks.length; bi++) {
          final block = day.blocks[bi];
          final blockId = '${dayId}_b${bi + 1}';
          final clonedExercises = <ExerciseModel>[];
          for (var ei = 0; ei < block.exercises.length; ei++) {
            final ex = block.exercises[ei];
            clonedExercises.add(
              ex.copyWith(
                id: '${blockId}_e${ei + 1}',
                repScheme: ex.repScheme == null ? null : List<int?>.from(ex.repScheme!),
              ),
            );
          }
          clonedBlocks.add(
            block.copyWith(id: blockId, exercises: clonedExercises),
          );
        }
        clonedDays.add(
          day.copyWith(
            id: dayId,
            muscles: List<String>.from(day.muscles),
            blocks: clonedBlocks,
          ),
        );
      }
      clonedWeeks.add(week.copyWith(id: weekId, days: clonedDays));
    }

    BonusDayModel? clonedBonus;
    if (bonusDay != null) {
      final bDay = bonusDay!.day;
      final bDayId = '${newProgramId}_bonus_d1';
      final bBlocks = <BlockModel>[];
      for (var bi = 0; bi < bDay.blocks.length; bi++) {
        final block = bDay.blocks[bi];
        final blockId = '${bDayId}_b${bi + 1}';
        final bEx = <ExerciseModel>[];
        for (var ei = 0; ei < block.exercises.length; ei++) {
          final ex = block.exercises[ei];
          bEx.add(
            ex.copyWith(
              id: '${blockId}_e${ei + 1}',
              repScheme: ex.repScheme == null ? null : List<int?>.from(ex.repScheme!),
            ),
          );
        }
        bBlocks.add(block.copyWith(id: blockId, exercises: bEx));
      }
      clonedBonus = BonusDayModel(
        id: '${newProgramId}_bonus',
        title: bonusDay!.title,
        day: bDay.copyWith(
          id: bDayId,
          muscles: List<String>.from(bDay.muscles),
          blocks: bBlocks,
        ),
      );
    }

    final cloned = ProgramModel(
      schemaVersion: schemaVersion,
      programId: newProgramId,
      programName: newName,
      sourceNote: sourceNote,
      category: effectiveCategory,
      trackKind: effectiveTrackKind,
      isRepeatingSplit: effectiveRepeating,
      sourceType: 'custom',
      localVersion: 1,
      sourceTrackId: programId,
      marketplaceTrackId: null,
      marketplaceVersion: null,
      authorUserId: null,
      setting: setting,
      level: level,
      daysPerWeek: daysPerWeek,
      schedule: schedule,
      description: description,
      weeklySets: Map<String, WeeklySets>.from(weeklySets),
      logModes: logModes == null ? null : Map<String, String>.from(logModes!),
      blockTypes: blockTypes == null ? null : Map<String, String>.from(blockTypes!),
      weeks: clonedWeeks,
      bonusDay: clonedBonus,
      openItems: List<String>.from(openItems),
    );

    if (library != null) {
      final computed = cloned.computeWeeklySetsFromLibrary(library);
      if (computed.isNotEmpty) {
        return cloned.copyWith(weeklySets: computed);
      }
    }
    return cloned;
  }

  /// Computes Week 1 direct, indirect, and effective hard sets per muscle
  /// group for exercises backed by [library], matching `tool/verify_assets.py`.
  Map<String, WeeklySets> computeWeeklySetsFromLibrary(LibraryModel library) {
    if (weeks.isEmpty) return const {};
    final direct = <String, int>{};
    final indirect = <String, int>{};

    for (final day in weeks.first.days) {
      for (final block in day.blocks) {
        for (final exercise in block.exercises) {
          final libId = exercise.libraryId;
          if (libId == null) continue;
          final role = library.exercises[libId];
          if (role == null) continue;
          final sets = exercise.targetSets > 0
              ? exercise.targetSets
              : block.targetSets;
          for (final muscle in role.primary) {
            direct[muscle] = (direct[muscle] ?? 0) + sets;
          }
          for (final muscle in role.secondary) {
            indirect[muscle] = (indirect[muscle] ?? 0) + sets;
          }
        }
      }
    }

    final muscles = {...direct.keys, ...indirect.keys};
    final result = <String, WeeklySets>{};
    for (final muscle in muscles) {
      final d = direct[muscle] ?? 0;
      final ind = indirect[muscle] ?? 0;
      if (d == 0 && ind == 0) continue;
      final eff = d + ind * (muscle == 'shoulders' ? 0.25 : 0.5);
      result[muscle] = WeeklySets(direct: d, indirect: ind, effective: eff);
    }
    return result;
  }

  /// Validates structural integrity of this track before saving/importing.
  List<String> validateTrack() {
    final errors = <String>[];
    if (programId.trim().isEmpty) {
      errors.add('programId must not be empty');
    }
    if (programName.trim().isEmpty) {
      errors.add('programName must not be empty');
    }
    if (weeks.isEmpty) {
      errors.add('Track must have at least one week');
      return errors;
    }
    var trainingDayCount = 0;
    for (final week in weeks) {
      if (week.id.trim().isEmpty || week.title.trim().isEmpty) {
        errors.add('Every week must have an id and title');
      }
      if (week.days.isEmpty) {
        errors.add('Week "${week.title}" must have at least one day');
      }
      for (final day in week.days) {
        if (day.id.trim().isEmpty || day.name.trim().isEmpty) {
          errors.add('Every day must have an id and name');
        }
        if (day.isRestDay) continue;
        trainingDayCount++;
        if (day.blocks.isEmpty) {
          errors.add('Day "${day.name}" must have at least one block');
        }
        for (final block in day.blocks) {
          if (block.id.trim().isEmpty || block.name.trim().isEmpty) {
            errors.add('Every block must have an id and name');
          }
          if (block.exercises.isEmpty) {
            errors.add('Block "${block.name}" must have at least one exercise');
          }
          for (final ex in block.exercises) {
            if (ex.id.trim().isEmpty || ex.name.trim().isEmpty) {
              errors.add('Every exercise must have an id and name');
            }
            if (ex.targetSets < 1) {
              errors.add('Exercise "${ex.name}" must have targetSets >= 1');
            }
            if (!validLogModes.contains(ex.logMode)) {
              errors.add('Exercise "${ex.name}" has invalid logMode "${ex.logMode}"');
            }
          }
        }
      }
    }
    if (trainingDayCount == 0) {
      errors.add('Track must have at least one non-rest training day');
    }
    return errors;
  }
}

class BonusDayModel {
  final String id;
  final String title;
  final DayModel day;

  const BonusDayModel({
    required this.id,
    required this.title,
    required this.day,
  });

  factory BonusDayModel.fromJson(Map<String, dynamic> json) {
    return BonusDayModel(
      id: json['id'] as String,
      title: json['title'] as String,
      day: DayModel.fromJson(json['day'] as Map<String, dynamic>),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'day': day.toJson(),
  };
}

class WeekModel {
  final int number;
  final String id;
  final String title;

  /// What the week is for, shown under the week title.
  final String? focus;
  final String? instructions;
  final List<DayModel> days;

  WeekModel({
    required this.number,
    required this.id,
    required this.title,
    this.focus,
    this.instructions,
    required this.days,
  });

  /// Days with work to do; rest days are never started or logged.
  List<DayModel> get trainingDays =>
      days.where((day) => !day.isRestDay).toList();

  factory WeekModel.fromJson(Map<String, dynamic> json) {
    return WeekModel(
      number: _asInt(json['number']) ?? 1,
      id: json['id'] as String,
      title: json['title'] as String,
      focus: json['focus'] as String?,
      instructions: json['instructions'] as String?,
      days:
          (json['days'] as List<dynamic>?)
              ?.map((d) => DayModel.fromJson(d as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }

  WeekModel copyWith({
    int? number,
    String? id,
    String? title,
    String? focus,
    String? instructions,
    List<DayModel>? days,
  }) {
    return WeekModel(
      number: number ?? this.number,
      id: id ?? this.id,
      title: title ?? this.title,
      focus: focus ?? this.focus,
      instructions: instructions ?? this.instructions,
      days: days ?? this.days,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'number': number,
      'id': id,
      'title': title,
      'focus': focus,
      'instructions': instructions,
      'days': days.map((d) => d.toJson()).toList(),
    };
  }
}

class DayModel {
  final String id;
  final String name;
  final int order;

  /// Session category from the track file (strength, endurance, rest, ...).
  final String? type;
  final String? instructions;

  /// Authored session length; preferred over the per-set estimate.
  final int? estimatedDurationSeconds;

  /// Muscle-group ids the session mainly trains (splits only).
  final List<String> muscles;
  final bool? needsReview;
  final String? reviewNote;
  final List<BlockModel> blocks;

  DayModel({
    required this.id,
    required this.name,
    required this.order,
    this.type,
    this.instructions,
    this.estimatedDurationSeconds,
    this.muscles = const [],
    this.needsReview,
    this.reviewNote,
    required this.blocks,
  });

  /// A day marked `type: "rest"` in the track file. It has nothing to log
  /// and never blocks week progression.
  bool get isRestDay => type == 'rest';

  factory DayModel.fromJson(Map<String, dynamic> json) {
    return DayModel(
      id: json['id'] as String,
      name: json['name'] as String,
      order: _asInt(json['order']) ?? 1,
      type: json['type'] as String?,
      instructions: json['instructions'] as String?,
      estimatedDurationSeconds: _asInt(json['estimatedDurationSeconds']),
      muscles:
          (json['muscles'] as List<dynamic>?)
              ?.map((m) => m.toString())
              .toList() ??
          const [],
      needsReview: json['needsReview'] as bool?,
      reviewNote: json['reviewNote'] as String?,
      blocks:
          (json['blocks'] as List<dynamic>?)
              ?.map((b) => BlockModel.fromJson(b as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }

  DayModel copyWith({
    String? id,
    String? name,
    int? order,
    String? type,
    String? instructions,
    int? estimatedDurationSeconds,
    List<String>? muscles,
    bool? needsReview,
    String? reviewNote,
    List<BlockModel>? blocks,
  }) {
    return DayModel(
      id: id ?? this.id,
      name: name ?? this.name,
      order: order ?? this.order,
      type: type ?? this.type,
      instructions: instructions ?? this.instructions,
      estimatedDurationSeconds:
          estimatedDurationSeconds ?? this.estimatedDurationSeconds,
      muscles: muscles ?? this.muscles,
      needsReview: needsReview ?? this.needsReview,
      reviewNote: reviewNote ?? this.reviewNote,
      blocks: blocks ?? this.blocks,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'order': order,
      'type': type,
      'instructions': instructions,
      'estimatedDurationSeconds': estimatedDurationSeconds,
      'muscles': muscles,
      'needsReview': needsReview,
      'reviewNote': reviewNote,
      'blocks': blocks.map((b) => b.toJson()).toList(),
    };
  }
}

class BlockModel {
  final String id;
  final String name;
  final String type; // straight, superset, triSet, giantSet, dropSet, restPause
  final int targetSets;
  final String? instructions;
  final int? dropsPerSet;

  /// Rest after each set (or round) in this block; 0 means move straight on.
  /// Null falls back to [defaultRestSeconds].
  final int? restSeconds;
  final bool? needsReview;
  final String? reviewNote;
  final List<ExerciseModel> exercises;

  static const defaultRestSeconds = 60;

  BlockModel({
    required this.id,
    required this.name,
    required this.type,
    required this.targetSets,
    this.instructions,
    this.dropsPerSet,
    this.restSeconds,
    this.needsReview,
    this.reviewNote,
    required this.exercises,
  });

  factory BlockModel.fromJson(Map<String, dynamic> json) {
    return BlockModel(
      id: json['id'] as String,
      name: json['name'] as String,
      type: json['type'] as String,
      targetSets: _asInt(json['targetSets']) ?? 1,
      instructions: json['instructions'] as String?,
      dropsPerSet: _asInt(json['dropsPerSet']),
      restSeconds: _asInt(json['restSeconds']),
      needsReview: json['needsReview'] as bool?,
      reviewNote: json['reviewNote'] as String?,
      exercises:
          (json['exercises'] as List<dynamic>?)
              ?.map((e) => ExerciseModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }

  BlockModel copyWith({
    String? id,
    String? name,
    String? type,
    int? targetSets,
    String? instructions,
    int? dropsPerSet,
    int? restSeconds,
    bool? needsReview,
    String? reviewNote,
    List<ExerciseModel>? exercises,
  }) {
    return BlockModel(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      targetSets: targetSets ?? this.targetSets,
      instructions: instructions ?? this.instructions,
      dropsPerSet: dropsPerSet ?? this.dropsPerSet,
      restSeconds: restSeconds ?? this.restSeconds,
      needsReview: needsReview ?? this.needsReview,
      reviewNote: reviewNote ?? this.reviewNote,
      exercises: exercises ?? this.exercises,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'targetSets': targetSets,
      'instructions': instructions,
      'dropsPerSet': dropsPerSet,
      'restSeconds': restSeconds,
      'needsReview': needsReview,
      'reviewNote': reviewNote,
      'exercises': exercises.map((e) => e.toJson()).toList(),
    };
  }
}

class ExerciseModel {
  final String id;
  final int order;
  final String name;
  final String? prescription;
  final bool prescriptionComplete;
  final int targetSets;
  final List<int?>? repScheme;
  final int? repTarget;
  final String? repUnit;
  // weightReps, repsOnly, time, distance, cumulative, failure
  final String logMode;

  /// Target distance per set for `distance` exercises (runs, intervals).
  final double? distanceMeters;

  /// How to perform the movement, shown under the prescription.
  final String? instructions;

  /// `each` when the prescription applies per side.
  final String? side;

  /// Id of the matching Explore library entry, which has photos and steps.
  final String? libraryId;
  final String? videoUrl;
  final bool? needsReview;
  final String? reviewNote;

  ExerciseModel({
    required this.id,
    required this.order,
    required this.name,
    this.prescription,
    this.prescriptionComplete = true,
    required this.targetSets,
    this.repScheme,
    this.repTarget,
    this.repUnit,
    required this.logMode,
    this.distanceMeters,
    this.instructions,
    this.side,
    this.libraryId,
    this.videoUrl,
    this.needsReview,
    this.reviewNote,
  });

  Uri get exerciseVideoUri {
    final configuredUrl = videoUrl?.trim();
    final parsedUrl = configuredUrl == null || configuredUrl.isEmpty
        ? null
        : Uri.tryParse(configuredUrl);

    return parsedUrl ??
        Uri.https('www.youtube.com', '/results', {
          'search_query': '$name exercise tutorial shorts',
        });
  }

  /// Accepts the simpler track format too: `logMode: "reps"`, a single
  /// `reps`/`targetReps` per set, and `durationSeconds` for timed holds.
  /// `distance` exercises take their target from `distanceMeters`.
  factory ExerciseModel.fromJson(Map<String, dynamic> json) {
    final targetSets = _asInt(json['targetSets']) ?? 1;
    var repScheme = json['repScheme'] is num
        ? [(json['repScheme'] as num).toInt()]
        : (json['repScheme'] as List<dynamic>?)?.map(_asInt).toList();
    var repUnit = json['repUnit'] as String?;
    final reps = _asInt(json['targetReps'] ?? json['reps']);
    final duration = _asInt(json['durationSeconds']);
    if (repScheme == null && reps != null) {
      repScheme = List.filled(targetSets, reps);
    } else if (repScheme == null && duration != null) {
      repScheme = [duration];
      repUnit ??= 'sec';
    }
    final logMode = json['logMode'] as String? ?? 'weightReps';

    return ExerciseModel(
      id: json['id'] as String,
      order: _asInt(json['order']) ?? 1,
      name: json['name'] as String,
      prescription: json['prescription'] as String?,
      prescriptionComplete: json['prescriptionComplete'] as bool? ?? true,
      targetSets: targetSets,
      repScheme: repScheme,
      repTarget: _asInt(json['repTarget']),
      repUnit: repUnit,
      logMode: logMode == 'reps' ? 'repsOnly' : logMode,
      distanceMeters: (json['distanceMeters'] as num?)?.toDouble(),
      instructions: json['instructions'] as String?,
      side: json['side'] as String?,
      libraryId: json['libraryId'] as String?,
      videoUrl: json['videoUrl'] as String?,
      needsReview: json['needsReview'] as bool?,
      reviewNote: json['reviewNote'] as String?,
    );
  }

  ExerciseModel copyWith({
    String? id,
    int? order,
    String? name,
    String? prescription,
    bool? prescriptionComplete,
    int? targetSets,
    List<int?>? repScheme,
    int? repTarget,
    String? repUnit,
    String? logMode,
    double? distanceMeters,
    String? instructions,
    String? side,
    String? libraryId,
    String? videoUrl,
    bool? needsReview,
    String? reviewNote,
  }) {
    return ExerciseModel(
      id: id ?? this.id,
      order: order ?? this.order,
      name: name ?? this.name,
      prescription: prescription ?? this.prescription,
      prescriptionComplete: prescriptionComplete ?? this.prescriptionComplete,
      targetSets: targetSets ?? this.targetSets,
      repScheme: repScheme ?? this.repScheme,
      repTarget: repTarget ?? this.repTarget,
      repUnit: repUnit ?? this.repUnit,
      logMode: logMode ?? this.logMode,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      instructions: instructions ?? this.instructions,
      side: side ?? this.side,
      libraryId: libraryId ?? this.libraryId,
      videoUrl: videoUrl ?? this.videoUrl,
      needsReview: needsReview ?? this.needsReview,
      reviewNote: reviewNote ?? this.reviewNote,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'order': order,
      'name': name,
      'prescription': prescription,
      'prescriptionComplete': prescriptionComplete,
      'targetSets': targetSets,
      'repScheme': repScheme,
      'repTarget': repTarget,
      'repUnit': repUnit,
      'logMode': logMode,
      'distanceMeters': distanceMeters,
      'instructions': instructions,
      'side': side,
      'libraryId': libraryId,
      'videoUrl': videoUrl,
      'needsReview': needsReview,
      'reviewNote': reviewNote,
    };
  }
}
