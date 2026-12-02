import 'package:drift/drift.dart';

/// Local JSON cache for Training Crew groups, member rosters, and feeds so
/// previously fetched crews remain browsable offline across cold starts.
class CrewCache extends Table {
  TextColumn get cacheKey => text()();
  TextColumn get jsonData => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {cacheKey};
}
