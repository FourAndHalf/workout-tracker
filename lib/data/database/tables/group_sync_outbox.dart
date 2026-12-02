import 'package:drift/drift.dart';

/// Local outbox of completed workout summaries waiting to be uploaded to the
/// user's joined Training Crew groups. Persisted in SQLite so finishing a
/// workout offline never blocks or drops data.
class GroupSyncOutbox extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get localSessionId => integer()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get nextRetryAt => dateTime().nullable()();
}
