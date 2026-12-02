import '../../data/database/app_database.dart';
import '../../data/models/library_model.dart';

/// Isolation and accessory movements that should not clutter the Strength trend
/// picker even when performed with weights or tagged `compound` in the library.
final _excludedAccessories = RegExp(
  r'\b('
  r'curls?|fly|flyes?|raises?|'
  r'triceps?\s+extensions?|leg\s+extensions?|back\s+extensions?|'
  r'overhead\b.*\bextensions?|cable\b.*\bextensions?|'
  r'pushdowns?|kickbacks?|shrugs?|calf|calves|crunch(?:es)?|plank|'
  r'wrist|forearm|skulls?|french\s+press|triceps?\s+press|pullover|'
  r'cross\s*over|pec\s+deck|adductor|abductor|anterior\s+tib|'
  r'bus\s+drivers?|around\s+the\s+world|partials|face\s+pulls?|'
  r'wood\s+chop|upright\s+rows?|rear\s+delt|rears|lateral|'
  r'pull\s+through|sissy|glute\s+ham'
  r')\b',
  caseSensitive: false,
);

/// Major multi-joint compound patterns used when an exercise is not present in
/// the bundled Explore library (e.g., legacy programs or custom names).
final _compoundLiftPattern = RegExp(
  r'\b('
  r'squats?|leg\s+press|lunges?|step[\s-]ups?|'
  r'deadlifts?|rdl|hip\s+thrusts?|stiff[\s-]leg|good\s+mornings?|rack\s+pulls?|'
  r'bench|chest\s+press|shoulder\s+press|overhead\s+press|military\s+press|'
  r'arnold\b.*\bpress|incline\b.*\bpress|decline\b.*\bpress|db\s+press|'
  r'floor\s+press|standing\s+dumbbell\s+press|barrel\s+press|coffin\s+press|'
  r'push\s+press|ohp|dips?|'
  r'rows?|pull[\s-]?downs?|pull[\s-]?ups?|chin[\s-]?ups?'
  r')\b',
  caseSensitive: false,
);

/// Returns true when [exerciseName] represents a high-impact compound lift
/// worth tracking on the Strength trend chart.
bool isHighImpactStrengthExercise(
  String exerciseName, {
  LibraryModel? library,
  Map<String, LibraryExercise>? libraryByName,
}) {
  final trimmed = exerciseName.trim();
  if (trimmed.isEmpty) return false;
  if (_excludedAccessories.hasMatch(trimmed)) return false;

  final normalized = trimmed.toLowerCase();
  final libraryEntry = libraryByName != null
      ? libraryByName[normalized]
      : _lookupByName(library, normalized);
  if (libraryEntry != null) {
    return libraryEntry.mechanic == 'compound';
  }

  return _compoundLiftPattern.hasMatch(trimmed);
}

LibraryExercise? _lookupByName(LibraryModel? library, String normalizedName) {
  if (library == null) return null;
  for (final exercise in library.exercises.values) {
    if (exercise.name.toLowerCase() == normalizedName) {
      return exercise;
    }
  }
  return null;
}

class _ExerciseImpact {
  final Set<DateTime> weightedDays = <DateTime>{};
  double maxWeight = 0;
}

/// Filters [logs] to exercises that genuinely have weighted sets logged and
/// represent high-impact compound lifts, ordered by progress impact:
/// 1. Most distinct weighted training days (so trend-ready lifts appear first)
/// 2. Heaviest logged weight
/// 3. Alphabetical name
List<String> strengthTrendExerciseNames(
  List<ExerciseLog> logs, {
  LibraryModel? library,
}) {
  final libraryByName = library == null
      ? null
      : {
          for (final exercise in library.exercises.values)
            exercise.name.toLowerCase(): exercise,
        };

  final stats = <String, _ExerciseImpact>{};
  for (final log in logs) {
    final weight = log.weight;
    if (weight == null || weight <= 0) continue;
    if (log.logMode == 'time' || log.logMode == 'distance') continue;

    final name = log.exerciseName;
    final existing = stats[name];
    if (existing == null &&
        !isHighImpactStrengthExercise(
          name,
          library: library,
          libraryByName: libraryByName,
        )) {
      continue;
    }

    final impact = existing ?? (stats[name] = _ExerciseImpact());
    impact.weightedDays.add(
      DateTime(log.loggedAt.year, log.loggedAt.month, log.loggedAt.day),
    );
    if (weight > impact.maxWeight) {
      impact.maxWeight = weight;
    }
  }

  final names = stats.keys.toList()
    ..sort((a, b) {
      final impactA = stats[a]!;
      final impactB = stats[b]!;
      final daysCompare = impactB.weightedDays.length.compareTo(
        impactA.weightedDays.length,
      );
      if (daysCompare != 0) return daysCompare;
      final weightCompare = impactB.maxWeight.compareTo(impactA.maxWeight);
      if (weightCompare != 0) return weightCompare;
      return a.compareTo(b);
    });
  return names;
}
