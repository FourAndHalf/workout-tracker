import 'package:drift/drift.dart';

/// Persisted ledger of unlocked Calibrated Foundry Plate milestone tokens.
class MilestoneTokens extends Table {
  IntColumn get milestoneCount => integer()();
  TextColumn get tokenCode => text()();
  TextColumn get title => text()();
  DateTimeColumn get unlockedAt => dateTime().withDefault(currentDateAndTime)();
  IntColumn get workoutCountAtUnlock => integer()();
  IntColumn get triggerSessionId => integer().nullable()();

  @override
  Set<Column> get primaryKey => {milestoneCount};
}
