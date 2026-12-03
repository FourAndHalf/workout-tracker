import 'package:drift/drift.dart';

class Programs extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get sourceNote => text().nullable()();
  TextColumn get jsonData => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  TextColumn get sourceType => text().withDefault(const Constant('bundled'))();
  TextColumn get trackKind => text().withDefault(const Constant('program'))();
  BoolColumn get isRepeatingSplit =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isEnrolled => boolean().withDefault(const Constant(true))();
  IntColumn get localVersion => integer().withDefault(const Constant(1))();
  TextColumn get sourceTrackId => text().nullable()();
  TextColumn get marketplaceTrackId => text().nullable()();
  IntColumn get marketplaceVersion => integer().nullable()();
  TextColumn get authorUserId => text().nullable()();
  DateTimeColumn get updatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
