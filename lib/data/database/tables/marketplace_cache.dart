import 'package:drift/drift.dart';

/// Local JSON cache for Workout Marketplace discovery listings and track details
/// so previously fetched tracks remain browsable offline across cold starts.
class MarketplaceCache extends Table {
  TextColumn get cacheKey => text()();
  TextColumn get jsonData => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {cacheKey};
}
