import 'package:drift/drift.dart';

/// Local outbox of pending activity reactions waiting to sync to Supabase.
/// Enforces one coalesced pending intent per `(activityId, emoji)`.
class CrewReactionOutbox extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get groupId => text()();
  TextColumn get activityId => text()();
  TextColumn get emoji => text()();
  BoolColumn get desiredPresent => boolean()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get nextRetryAt => dateTime().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {activityId, emoji},
  ];
}
