import 'dart:math' as math;

import '../../../data/models/library_model.dart';
import '../../../data/models/program_model.dart';
import '../../../data/repositories/workout_repository.dart';

/// Metadata for a supported workout block type.
class BlockTypeOption {
  final String id;
  final String label;

  const BlockTypeOption(this.id, this.label);
}

/// Metadata for a supported exercise log mode.
class LogModeOption {
  final String id;
  final String label;

  const LogModeOption(this.id, this.label);
}

const List<BlockTypeOption> supportedBlockTypes = [
  BlockTypeOption('straight', 'Straight'),
  BlockTypeOption('superset', 'Superset'),
  BlockTypeOption('triSet', 'Tri-set'),
  BlockTypeOption('giantSet', 'Giant set'),
  BlockTypeOption('dropSet', 'Drop set'),
  BlockTypeOption('restPause', 'Rest-pause'),
  BlockTypeOption('warmup', 'Warm-up'),
  BlockTypeOption('mobility', 'Mobility'),
  BlockTypeOption('strength', 'Strength'),
  BlockTypeOption('conditioning', 'Conditioning'),
  BlockTypeOption('circuit', 'Circuit'),
  BlockTypeOption('endurance', 'Endurance'),
  BlockTypeOption('intervals', 'Intervals'),
  BlockTypeOption('recovery', 'Recovery'),
  BlockTypeOption('cooldown', 'Cool-down'),
];

const List<LogModeOption> supportedLogModes = [
  LogModeOption('weightReps', 'Weight & Reps'),
  LogModeOption('repsOnly', 'Reps Only'),
  LogModeOption('time', 'Timed'),
  LogModeOption('distance', 'Distance'),
  LogModeOption('cumulative', 'Rest-Pause'),
  LogModeOption('failure', 'To Failure'),
];

const List<int> restSecondPresets = [0, 30, 45, 60, 90, 120, 180];

const List<String> trackSettingOptions = ['gym', 'home', 'both'];

const List<String> trackLevelOptions = [
  'Beginner',
  'Intermediate',
  'Advanced',
];

String blockTypeLabel(String type) {
  for (final option in supportedBlockTypes) {
    if (option.id == type) return option.label;
  }
  return 'Straight';
}

String logModeLabel(String mode) {
  for (final option in supportedLogModes) {
    if (option.id == mode) return option.label;
  }
  return mode;
}

String trackSettingLabel(String setting) {
  switch (setting) {
    case 'home':
      return 'Home';
    case 'both':
      return 'Both';
    case 'gym':
    default:
      return 'Gym';
  }
}

/// Monotonic + random ID generator guaranteeing unique instance IDs even
/// within tight synchronous loops or tests.
class TrackIdGenerator {
  TrackIdGenerator._();

  static int _counter = 0;
  static final math.Random _random = math.Random();

  static String mint(String prefix) {
    _counter++;
    final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final seq = _counter.toRadixString(36);
    final rand = _random.nextInt(0xFFFF).toRadixString(36);
    return '${prefix}_${ts}_${seq}_$rand';
  }

  static String mintProgramId(String name) {
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final base = slug.isEmpty ? 'track' : slug;
    final clipped = base.length > 28 ? base.substring(0, 28) : base;
    return mint('custom-$clipped');
  }
}

/// Formats a clean prescription string for any [logMode] so
/// `CatalogTrackDetailScreen` and `ExerciseTile` never display blank values.
String formatExercisePrescription({
  required String logMode,
  required int targetSets,
  String? repsLabel,
  List<int?>? repScheme,
  int? repTarget,
  int? durationSeconds,
  double? distanceMeters,
}) {
  final safeSets = targetSets < 1 ? 1 : targetSets;
  switch (logMode) {
    case 'time':
      final secs = durationSeconds ?? repScheme?.whereType<int>().firstOrNull;
      if (secs != null && secs > 0) {
        return safeSets == 1 ? '${secs}s' : '$safeSets × ${secs}s';
      }
      final fallback = repsLabel?.trim();
      if (fallback != null && fallback.isNotEmpty) {
        return safeSets == 1 ? fallback : '$safeSets × $fallback';
      }
      return '$safeSets ${safeSets == 1 ? 'set' : 'sets'}';
    case 'distance':
      if (distanceMeters != null && distanceMeters > 0) {
        final dist = formatDistance(distanceMeters);
        return safeSets == 1 ? dist : '$safeSets × $dist';
      }
      return '$safeSets ${safeSets == 1 ? 'set' : 'sets'}';
    case 'cumulative':
      final target = (repTarget != null && repTarget > 0) ? repTarget : 100;
      return '$safeSets sets / Rest Pause to $target reps';
    case 'weightReps':
    case 'repsOnly':
    case 'failure':
    default:
      final label = _resolveRepsLabel(
        repsLabel: repsLabel,
        repScheme: repScheme,
        repTarget: repTarget,
      );
      if (label != null && label.isNotEmpty) {
        return '$safeSets × $label';
      }
      return '$safeSets ${safeSets == 1 ? 'set' : 'sets'}';
  }
}

String? _resolveRepsLabel({
  String? repsLabel,
  List<int?>? repScheme,
  int? repTarget,
}) {
  final trimmed = repsLabel?.trim();
  if (trimmed != null && trimmed.isNotEmpty) {
    return trimmed.replaceAll('-', '–');
  }
  final nonNull = repScheme?.whereType<int>().toList() ?? const <int>[];
  if (nonNull.isNotEmpty) {
    final unique = nonNull.toSet();
    if (unique.length == 1) {
      return '${unique.first}';
    }
    return nonNull.join(', ');
  }
  if (repTarget != null && repTarget > 0) {
    return '$repTarget';
  }
  return null;
}

/// Parses a user-entered reps string (e.g. `'10'`, `'8–12'`, `'12, 10, 8'`)
/// into normalized `(repsLabel, repScheme)`.
(String?, List<int?>?) parseRepsInput(String raw, int targetSets) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) return (null, null);

  final single = int.tryParse(cleaned);
  if (single != null && single > 0) {
    return ('$single', List<int?>.filled(targetSets < 1 ? 1 : targetSets, single));
  }

  if (cleaned.contains(',')) {
    final parts = cleaned
        .split(',')
        .map((s) => int.tryParse(s.trim()))
        .whereType<int>()
        .where((v) => v > 0)
        .toList();
    if (parts.isNotEmpty) {
      return (parts.join(', '), parts);
    }
  }

  return (cleaned.replaceAll('-', '–'), null);
}

class ExerciseDraft {
  final String id;
  final int order;
  final String name;
  final String logMode;
  final int targetSets;
  final List<int?>? repScheme;
  final int? repTarget;
  final String? repUnit;
  final int? durationSeconds;
  final double? distanceMeters;
  final String? repsLabel;
  final String? instructions;
  final String? side;
  final String? libraryId;
  final String? videoUrl;

  /// Preserved prescription text from an imported/existing exercise; cleared
  /// whenever prescription-affecting parameters are edited so auto-formatting
  /// regenerates a clean string.
  final String? preservedPrescription;

  const ExerciseDraft({
    required this.id,
    this.order = 1,
    required this.name,
    this.logMode = 'weightReps',
    this.targetSets = 3,
    this.repScheme,
    this.repTarget,
    this.repUnit,
    this.durationSeconds,
    this.distanceMeters,
    this.repsLabel,
    this.instructions,
    this.side,
    this.libraryId,
    this.videoUrl,
    this.preservedPrescription,
  });

  factory ExerciseDraft.fromExercise(
    ExerciseModel model, {
    bool freshId = false,
  }) {
    final id = freshId ? TrackIdGenerator.mint('ex') : model.id;
    final duration = model.logMode == 'time'
        ? model.repScheme?.whereType<int>().firstOrNull
        : null;
    final inferredRepsLabel = _inferRepsLabel(model);
    return ExerciseDraft(
      id: id,
      order: model.order,
      name: model.name,
      logMode: model.logMode,
      targetSets: model.targetSets < 1 ? 1 : model.targetSets,
      repScheme: model.repScheme == null
          ? null
          : List<int?>.from(model.repScheme!),
      repTarget: model.repTarget,
      repUnit: model.repUnit,
      durationSeconds: duration,
      distanceMeters: model.distanceMeters,
      repsLabel: inferredRepsLabel,
      instructions: model.instructions,
      side: model.side,
      libraryId: model.libraryId,
      videoUrl: model.videoUrl,
      preservedPrescription:
          (model.prescription != null && model.prescription!.trim().isNotEmpty)
          ? model.prescription
          : null,
    );
  }

  static String? _inferRepsLabel(ExerciseModel model) {
    if (model.logMode == 'time' ||
        model.logMode == 'distance' ||
        model.logMode == 'cumulative') {
      return null;
    }
    final fromScheme = _resolveRepsLabel(
      repScheme: model.repScheme,
      repTarget: model.repTarget,
    );
    if (fromScheme != null) return fromScheme;
    final rx = model.prescription?.trim();
    if (rx == null || rx.isEmpty) return null;
    final match = RegExp(r'^\d+\s*[×xX]\s*(.+)$').firstMatch(rx);
    if (match != null) {
      return match.group(1)?.trim();
    }
    return null;
  }

  /// Creates a new library-backed exercise draft, always minting a fresh
  /// unique [id] (never reusing [exercise.id] as the instance ID).
  factory ExerciseDraft.fromLibrary(
    LibraryExercise exercise, {
    int order = 1,
    String? logMode,
    int targetSets = 3,
    String? repsLabel = '10',
    int? durationSeconds,
    double? distanceMeters,
    int? repTarget,
    String? instructions,
  }) {
    final effectiveMode = logMode ?? (exercise.timed ? 'time' : 'weightReps');
    final effectiveDuration =
        effectiveMode == 'time' ? (durationSeconds ?? 45) : null;
    final (parsedLabel, parsedScheme) =
        (effectiveMode == 'weightReps' ||
            effectiveMode == 'repsOnly' ||
            effectiveMode == 'failure')
        ? parseRepsInput(repsLabel ?? '10', targetSets)
        : (null, null);

    return ExerciseDraft(
      id: TrackIdGenerator.mint('ex'),
      order: order,
      name: exercise.name,
      logMode: effectiveMode,
      targetSets: targetSets < 1 ? 1 : targetSets,
      repScheme: effectiveMode == 'time' && effectiveDuration != null
          ? [effectiveDuration]
          : parsedScheme,
      repTarget: effectiveMode == 'cumulative' ? (repTarget ?? 100) : repTarget,
      repUnit: effectiveMode == 'time' ? 'sec' : null,
      durationSeconds: effectiveDuration,
      distanceMeters: effectiveMode == 'distance' ? distanceMeters : null,
      repsLabel: parsedLabel,
      instructions:
          instructions?.trim().isNotEmpty == true ? instructions!.trim() : null,
      libraryId: exercise.id,
    );
  }

  String get effectivePrescription {
    final preserved = preservedPrescription?.trim();
    if (preserved != null && preserved.isNotEmpty) {
      return preserved;
    }
    return formatExercisePrescription(
      logMode: logMode,
      targetSets: targetSets,
      repsLabel: repsLabel,
      repScheme: repScheme,
      repTarget: repTarget,
      durationSeconds: durationSeconds,
      distanceMeters: distanceMeters,
    );
  }

  ExerciseDraft copyWith({
    String? id,
    int? order,
    String? name,
    String? logMode,
    int? targetSets,
    List<int?>? repScheme,
    int? repTarget,
    String? repUnit,
    int? durationSeconds,
    double? distanceMeters,
    String? repsLabel,
    String? instructions,
    String? side,
    String? libraryId,
    String? videoUrl,
    String? preservedPrescription,
    bool clearPreservedPrescription = false,
    bool clearRepScheme = false,
    bool clearRepTarget = false,
    bool clearRepUnit = false,
    bool clearDurationSeconds = false,
    bool clearDistanceMeters = false,
    bool clearRepsLabel = false,
    bool clearInstructions = false,
    bool clearVideoUrl = false,
  }) {
    return ExerciseDraft(
      id: id ?? this.id,
      order: order ?? this.order,
      name: name ?? this.name,
      logMode: logMode ?? this.logMode,
      targetSets: targetSets ?? this.targetSets,
      repScheme: clearRepScheme ? null : (repScheme ?? this.repScheme),
      repTarget: clearRepTarget ? null : (repTarget ?? this.repTarget),
      repUnit: clearRepUnit ? null : (repUnit ?? this.repUnit),
      durationSeconds: clearDurationSeconds
          ? null
          : (durationSeconds ?? this.durationSeconds),
      distanceMeters: clearDistanceMeters
          ? null
          : (distanceMeters ?? this.distanceMeters),
      repsLabel: clearRepsLabel ? null : (repsLabel ?? this.repsLabel),
      instructions: clearInstructions
          ? null
          : (instructions ?? this.instructions),
      side: side ?? this.side,
      libraryId: libraryId ?? this.libraryId,
      videoUrl: clearVideoUrl ? null : (videoUrl ?? this.videoUrl),
      preservedPrescription: clearPreservedPrescription
          ? null
          : (preservedPrescription ?? this.preservedPrescription),
    );
  }

  ExerciseModel toExerciseModel({required int order}) {
    final safeSets = targetSets < 1 ? 1 : targetSets;
    List<int?>? outScheme = repScheme == null ? null : List<int?>.from(repScheme!);
    String? outUnit = repUnit;
    int? outTarget = repTarget;
    double? outDistance = distanceMeters;

    if (logMode == 'time') {
      final secs = durationSeconds ?? outScheme?.whereType<int>().firstOrNull;
      if (secs != null && secs > 0) {
        outScheme = [secs];
        outUnit ??= 'sec';
      }
      outDistance = null;
      outTarget = null;
    } else if (logMode == 'distance') {
      outScheme = null;
      outUnit = null;
      outTarget = null;
    } else if (logMode == 'cumulative') {
      outScheme = null;
      outUnit = null;
      outDistance = null;
    } else {
      outDistance = null;
      if (outScheme != null && outScheme.isNotEmpty) {
        final first = outScheme.whereType<int>().firstOrNull;
        if (first != null &&
            outScheme.every((v) => v == first) &&
            outScheme.length != safeSets) {
          outScheme = List<int?>.filled(safeSets, first);
        }
      }
    }

    return ExerciseModel(
      id: id,
      order: order,
      name: name.trim(),
      prescription: effectivePrescription,
      prescriptionComplete: true,
      targetSets: safeSets,
      repScheme: outScheme,
      repTarget: outTarget,
      repUnit: outUnit,
      logMode: logMode,
      distanceMeters: outDistance,
      instructions: instructions?.trim().isEmpty == true
          ? null
          : instructions?.trim(),
      side: side,
      libraryId: libraryId,
      videoUrl: videoUrl?.trim().isEmpty == true ? null : videoUrl?.trim(),
    );
  }
}

class BlockDraft {
  final String id;
  final String name;
  final String type;
  final int targetSets;
  final int restSeconds;
  final String? instructions;
  final int? dropsPerSet;
  final List<ExerciseDraft> exercises;

  const BlockDraft({
    required this.id,
    required this.name,
    this.type = 'straight',
    this.targetSets = 3,
    this.restSeconds = BlockModel.defaultRestSeconds,
    this.instructions,
    this.dropsPerSet,
    this.exercises = const [],
  });

  factory BlockDraft.empty({int index = 1}) {
    return BlockDraft(
      id: TrackIdGenerator.mint('blk'),
      name: 'Block $index',
      type: 'straight',
      targetSets: 3,
      restSeconds: BlockModel.defaultRestSeconds,
      exercises: const [],
    );
  }

  factory BlockDraft.fromBlock(
    BlockModel model, {
    bool freshIds = false,
  }) {
    return BlockDraft(
      id: freshIds ? TrackIdGenerator.mint('blk') : model.id,
      name: model.name,
      type: model.type,
      targetSets: model.targetSets < 1 ? 1 : model.targetSets,
      restSeconds: model.restSeconds ?? BlockModel.defaultRestSeconds,
      instructions: model.instructions,
      dropsPerSet: model.dropsPerSet,
      exercises: [
        for (final ex in model.exercises)
          ExerciseDraft.fromExercise(ex, freshId: freshIds),
      ],
    );
  }

  BlockDraft copyWith({
    String? id,
    String? name,
    String? type,
    int? targetSets,
    int? restSeconds,
    String? instructions,
    int? dropsPerSet,
    List<ExerciseDraft>? exercises,
    bool clearInstructions = false,
  }) {
    return BlockDraft(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      targetSets: targetSets ?? this.targetSets,
      restSeconds: restSeconds ?? this.restSeconds,
      instructions: clearInstructions
          ? null
          : (instructions ?? this.instructions),
      dropsPerSet: dropsPerSet ?? this.dropsPerSet,
      exercises: exercises ?? this.exercises,
    );
  }

  BlockModel toBlockModel() {
    final builtExercises = [
      for (var i = 0; i < exercises.length; i++)
        exercises[i].toExerciseModel(order: i + 1),
    ];
    final computedSets = builtExercises.isEmpty
        ? (targetSets < 1 ? 1 : targetSets)
        : builtExercises.map((e) => e.targetSets).reduce(math.max);
    return BlockModel(
      id: id,
      name: name.trim(),
      type: type,
      targetSets: computedSets,
      instructions: instructions?.trim().isEmpty == true
          ? null
          : instructions?.trim(),
      dropsPerSet: dropsPerSet,
      restSeconds: restSeconds,
      exercises: builtExercises,
    );
  }
}

class DayDraft {
  final String id;
  final String name;
  final int order;
  final String? type;
  final String? instructions;
  final int? durationMinutes;
  final List<String> muscles;
  final List<BlockDraft> blocks;

  const DayDraft({
    required this.id,
    required this.name,
    this.order = 1,
    this.type,
    this.instructions,
    this.durationMinutes,
    this.muscles = const [],
    this.blocks = const [],
  });

  bool get isRestDay => type == 'rest';

  factory DayDraft.empty({int order = 1, bool isRest = false}) {
    return DayDraft(
      id: TrackIdGenerator.mint('day'),
      name: isRest ? 'Rest Day' : 'Day $order',
      order: order,
      type: isRest ? 'rest' : 'strength',
      blocks: isRest ? const [] : [BlockDraft.empty(index: 1)],
    );
  }

  factory DayDraft.fromDay(
    DayModel model, {
    bool freshIds = false,
  }) {
    final authoredMinutes =
        model.estimatedDurationSeconds != null &&
            model.estimatedDurationSeconds! > 0
        ? (model.estimatedDurationSeconds! / 60).round().clamp(1, 999)
        : null;
    return DayDraft(
      id: freshIds ? TrackIdGenerator.mint('day') : model.id,
      name: model.name,
      order: model.order,
      type: model.type,
      instructions: model.instructions,
      durationMinutes: authoredMinutes,
      muscles: List<String>.from(model.muscles),
      blocks: [
        for (final b in model.blocks)
          BlockDraft.fromBlock(b, freshIds: freshIds),
      ],
    );
  }

  DayDraft copyWith({
    String? id,
    String? name,
    int? order,
    String? type,
    String? instructions,
    int? durationMinutes,
    List<String>? muscles,
    List<BlockDraft>? blocks,
    bool clearType = false,
    bool clearInstructions = false,
    bool clearDurationMinutes = false,
  }) {
    return DayDraft(
      id: id ?? this.id,
      name: name ?? this.name,
      order: order ?? this.order,
      type: clearType ? null : (type ?? this.type),
      instructions: clearInstructions
          ? null
          : (instructions ?? this.instructions),
      durationMinutes: clearDurationMinutes
          ? null
          : (durationMinutes ?? this.durationMinutes),
      muscles: muscles ?? this.muscles,
      blocks: blocks ?? this.blocks,
    );
  }

  DayModel toDayModel({required int order}) {
    final mins = durationMinutes;
    return DayModel(
      id: id,
      name: name.trim(),
      order: order,
      type: type,
      instructions: instructions?.trim().isEmpty == true
          ? null
          : instructions?.trim(),
      estimatedDurationSeconds: (mins != null && mins > 0) ? mins * 60 : null,
      muscles: List<String>.from(muscles),
      blocks: isRestDay
          ? const []
          : [for (final b in blocks) b.toBlockModel()],
    );
  }
}

class WeekDraft {
  final String id;
  final int number;
  final String title;
  final String? focus;
  final String? instructions;
  final List<DayDraft> days;

  const WeekDraft({
    required this.id,
    this.number = 1,
    required this.title,
    this.focus,
    this.instructions,
    this.days = const [],
  });

  factory WeekDraft.empty({int number = 1}) {
    return WeekDraft(
      id: TrackIdGenerator.mint('wk'),
      number: number,
      title: 'Week $number',
      days: [DayDraft.empty(order: 1)],
    );
  }

  factory WeekDraft.fromWeek(
    WeekModel model, {
    bool freshIds = false,
    int? numberOverride,
  }) {
    return WeekDraft(
      id: freshIds ? TrackIdGenerator.mint('wk') : model.id,
      number: numberOverride ?? model.number,
      title: model.title,
      focus: model.focus,
      instructions: model.instructions,
      days: [
        for (final d in model.days) DayDraft.fromDay(d, freshIds: freshIds),
      ],
    );
  }

  /// Deep-copies this week with fresh unique IDs on the week and every
  /// nested day, block, and exercise.
  WeekDraft duplicate({required int newNumber}) {
    return WeekDraft(
      id: TrackIdGenerator.mint('wk'),
      number: newNumber,
      title: 'Week $newNumber',
      focus: focus,
      instructions: instructions,
      days: [
        for (var i = 0; i < days.length; i++)
          DayDraft(
            id: TrackIdGenerator.mint('day'),
            name: days[i].name,
            order: i + 1,
            type: days[i].type,
            instructions: days[i].instructions,
            durationMinutes: days[i].durationMinutes,
            muscles: List<String>.from(days[i].muscles),
            blocks: [
              for (final b in days[i].blocks)
                BlockDraft(
                  id: TrackIdGenerator.mint('blk'),
                  name: b.name,
                  type: b.type,
                  targetSets: b.targetSets,
                  restSeconds: b.restSeconds,
                  instructions: b.instructions,
                  dropsPerSet: b.dropsPerSet,
                  exercises: [
                    for (final ex in b.exercises)
                      ex.copyWith(id: TrackIdGenerator.mint('ex')),
                  ],
                ),
            ],
          ),
      ],
    );
  }

  WeekDraft copyWith({
    String? id,
    int? number,
    String? title,
    String? focus,
    String? instructions,
    List<DayDraft>? days,
    bool clearFocus = false,
  }) {
    return WeekDraft(
      id: id ?? this.id,
      number: number ?? this.number,
      title: title ?? this.title,
      focus: clearFocus ? null : (focus ?? this.focus),
      instructions: instructions ?? this.instructions,
      days: days ?? this.days,
    );
  }

  WeekModel toWeekModel({required int number}) {
    return WeekModel(
      number: number,
      id: id,
      title: title.trim(),
      focus: focus?.trim().isEmpty == true ? null : focus?.trim(),
      instructions: instructions?.trim().isEmpty == true
          ? null
          : instructions?.trim(),
      days: [
        for (var i = 0; i < days.length; i++)
          days[i].toDayModel(order: i + 1),
      ],
    );
  }
}

class TrackDraft {
  final String programId;
  final String programName;
  final String description;
  final String setting;
  final String level;
  final String schedule;
  final bool isRepeatingSplit;
  final bool isEditingExisting;
  final int localVersion;
  final String? sourceTrackId;
  final String? marketplaceTrackId;
  final int? marketplaceVersion;
  final String? authorUserId;
  final String? sourceNote;
  final List<WeekDraft> weeks;

  const TrackDraft({
    required this.programId,
    this.programName = '',
    this.description = '',
    this.setting = 'gym',
    this.level = 'Intermediate',
    this.schedule = '',
    this.isRepeatingSplit = true,
    this.isEditingExisting = false,
    this.localVersion = 1,
    this.sourceTrackId,
    this.marketplaceTrackId,
    this.marketplaceVersion,
    this.authorUserId,
    this.sourceNote,
    required this.weeks,
  });

  factory TrackDraft.empty({bool isRepeatingSplit = true}) {
    return TrackDraft(
      programId: TrackIdGenerator.mintProgramId('custom'),
      isRepeatingSplit: isRepeatingSplit,
      weeks: [WeekDraft.empty(number: 1)],
    );
  }

  /// Creates a draft from an existing [ProgramModel].
  ///
  /// When [clone] is `false` (editing an existing track), all existing
  /// `week.id`, `day.id`, `block.id`, and `exercise.id` values are preserved so
  /// ongoing week/cycle completion tracking is never wiped.
  ///
  /// When [clone] is `true`, fresh unique IDs are minted for the track and
  /// every week, day, block, and exercise.
  factory TrackDraft.fromProgram(
    ProgramModel program, {
    bool clone = false,
  }) {
    final copiedName = clone
        ? _clippedCopyName(program.programName)
        : program.programName;
    final newProgramId = clone
        ? TrackIdGenerator.mintProgramId(copiedName)
        : program.programId;

    return TrackDraft(
      programId: newProgramId,
      programName: copiedName,
      description: program.description ?? '',
      setting: trackSettingOptions.contains(program.setting)
          ? program.setting!
          : 'gym',
      level: trackLevelOptions.contains(program.level)
          ? program.level!
          : 'Intermediate',
      schedule: program.schedule ?? '',
      isRepeatingSplit: program.isRepeatingSplit,
      isEditingExisting: !clone,
      localVersion: clone ? 1 : program.localVersion,
      sourceTrackId: clone ? program.programId : program.sourceTrackId,
      marketplaceTrackId: clone ? null : program.marketplaceTrackId,
      marketplaceVersion: clone ? null : program.marketplaceVersion,
      authorUserId: clone ? null : program.authorUserId,
      sourceNote: program.sourceNote,
      weeks: program.weeks.isEmpty
          ? [WeekDraft.empty(number: 1)]
          : [
              for (final w in program.weeks)
                WeekDraft.fromWeek(w, freshIds: clone),
            ],
    );
  }

  static String _clippedCopyName(String original) {
    const suffix = ' (Copy)';
    final trimmed = original.trim();
    if (trimmed.length + suffix.length <= 80) {
      return '$trimmed$suffix';
    }
    final maxBase = 80 - suffix.length;
    return '${trimmed.substring(0, maxBase).trimRight()}$suffix';
  }

  /// The weeks that are active given [isRepeatingSplit].
  List<WeekDraft> get activeWeeks => isRepeatingSplit
      ? (weeks.isEmpty ? const [] : [weeks.first])
      : weeks;

  TrackDraft copyWith({
    String? programId,
    String? programName,
    String? description,
    String? setting,
    String? level,
    String? schedule,
    bool? isRepeatingSplit,
    bool? isEditingExisting,
    int? localVersion,
    String? sourceTrackId,
    String? marketplaceTrackId,
    int? marketplaceVersion,
    String? authorUserId,
    String? sourceNote,
    List<WeekDraft>? weeks,
  }) {
    return TrackDraft(
      programId: programId ?? this.programId,
      programName: programName ?? this.programName,
      description: description ?? this.description,
      setting: setting ?? this.setting,
      level: level ?? this.level,
      schedule: schedule ?? this.schedule,
      isRepeatingSplit: isRepeatingSplit ?? this.isRepeatingSplit,
      isEditingExisting: isEditingExisting ?? this.isEditingExisting,
      localVersion: localVersion ?? this.localVersion,
      sourceTrackId: sourceTrackId ?? this.sourceTrackId,
      marketplaceTrackId: marketplaceTrackId ?? this.marketplaceTrackId,
      marketplaceVersion: marketplaceVersion ?? this.marketplaceVersion,
      authorUserId: authorUserId ?? this.authorUserId,
      sourceNote: sourceNote ?? this.sourceNote,
      weeks: weeks ?? this.weeks,
    );
  }

  /// Validates all structural and per-exercise rules before saving.
  List<String> validate() {
    final errors = <String>[];
    final trimmedName = programName.trim();
    if (trimmedName.length < 2 || trimmedName.length > 80) {
      errors.add('Track name must be 2 to 80 characters.');
    }

    final effectiveWeeks = activeWeeks;
    if (effectiveWeeks.isEmpty) {
      errors.add('Add at least one week.');
      return errors;
    }

    var trainingDays = 0;
    for (final week in effectiveWeeks) {
      if (week.title.trim().isEmpty) {
        errors.add('Every week must have a title.');
      }
      if (week.days.isEmpty) {
        errors.add('Week "${week.title}" must have at least one day.');
        continue;
      }
      for (final day in week.days) {
        if (day.name.trim().isEmpty) {
          errors.add('Every day must have a name.');
        }
        if (day.isRestDay) continue;
        trainingDays++;

        if (day.blocks.isEmpty) {
          errors.add('Day "${day.name}" must have at least one block.');
          continue;
        }
        for (final block in day.blocks) {
          if (block.name.trim().isEmpty) {
            errors.add('Every block in "${day.name}" must have a name.');
          }
          if (block.exercises.isEmpty) {
            errors.add(
              'Block "${block.name}" in "${day.name}" must have at least one exercise.',
            );
            continue;
          }
          for (final ex in block.exercises) {
            if (ex.name.trim().isEmpty) {
              errors.add('Every exercise must have a name.');
            }
            if (ex.targetSets < 1) {
              errors.add('Exercise "${ex.name}" must have at least 1 set.');
            }
            if (!ProgramModel.validLogModes.contains(ex.logMode)) {
              errors.add(
                'Exercise "${ex.name}" has unsupported log mode "${ex.logMode}".',
              );
            }
            if (ex.logMode == 'distance' &&
                (ex.distanceMeters == null || ex.distanceMeters! <= 0)) {
              errors.add(
                'Exercise "${ex.name}" requires a distance greater than 0.',
              );
            }
            if (ex.logMode == 'time') {
              final hasDuration = (ex.durationSeconds ?? 0) > 0;
              final hasScheme =
                  ex.repScheme != null &&
                  ex.repScheme!.whereType<int>().any((v) => v > 0);
              if (!hasDuration && !hasScheme) {
                errors.add(
                  'Exercise "${ex.name}" requires a duration greater than 0s.',
                );
              }
            }
            if (ex.logMode == 'cumulative' &&
                (ex.repTarget == null || ex.repTarget! <= 0)) {
              errors.add(
                'Exercise "${ex.name}" requires a rep target greater than 0.',
              );
            }
          }
        }
      }
    }

    if (trainingDays == 0) {
      errors.add('Track must include at least one non-rest training day.');
    }

    return errors;
  }

  /// Converts this draft into a clean [ProgramModel], computing [weeklySets]
  /// from [library] when available, setting `sourceType: 'custom'`, and
  /// bumping [localVersion] when editing an existing custom track.
  ProgramModel toProgramModel(LibraryModel? library) {
    final effectiveWeeks = activeWeeks;
    final builtWeeks = [
      for (var i = 0; i < effectiveWeeks.length; i++)
        effectiveWeeks[i].toWeekModel(number: i + 1),
    ];

    final firstTrainingCount = builtWeeks.isEmpty
        ? 1
        : builtWeeks.first.trainingDays.length;
    final effectiveKind = isRepeatingSplit ? 'split' : 'program';
    final effectiveCategory = isRepeatingSplit ? 'split' : null;
    final trimmedSchedule = schedule.trim();
    final trimmedDescription = description.trim();
    final computedSourceNote = [
      if (trimmedSchedule.isNotEmpty) trimmedSchedule,
      level,
      trackSettingLabel(setting),
    ].join(' · ');

    final nextVersion = isEditingExisting ? localVersion + 1 : localVersion;

    final model = ProgramModel(
      schemaVersion: 1,
      programId: programId,
      programName: programName.trim(),
      sourceNote: sourceNote?.trim().isNotEmpty == true
          ? sourceNote!.trim()
          : computedSourceNote,
      category: effectiveCategory,
      trackKind: effectiveKind,
      isRepeatingSplit: isRepeatingSplit,
      sourceType: 'custom',
      localVersion: nextVersion,
      sourceTrackId: sourceTrackId,
      marketplaceTrackId: marketplaceTrackId,
      marketplaceVersion: marketplaceVersion,
      authorUserId: authorUserId,
      setting: setting,
      level: level,
      daysPerWeek: firstTrainingCount < 1 ? 1 : firstTrainingCount,
      schedule: trimmedSchedule.isEmpty ? null : trimmedSchedule,
      description: trimmedDescription.isEmpty ? null : trimmedDescription,
      weeks: builtWeeks,
    );

    if (library != null) {
      final computedSets = model.computeWeeklySetsFromLibrary(library);
      return model.copyWith(weeklySets: computedSets);
    }
    return model;
  }
}
