import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/exercises/domain/exercise_classification.dart';

part 'app_database.g.dart';

/// Columns every syncable row carries (DESIGN.md › Data model rules).
/// Timestamps are always written as UTC.
mixin SyncColumns on Table {
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get synced => boolean().withDefault(const Constant(false))();
}

/// Stores a list of strings as a JSON array.
class StringListConverter extends TypeConverter<List<String>, String> {
  const StringListConverter();

  @override
  List<String> fromSql(String fromDb) =>
      (jsonDecode(fromDb) as List).cast<String>();

  @override
  String toSql(List<String> value) => jsonEncode(value);
}

/// Bundled seed exercises (dataset + calisthenics) and custom exercises.
/// Seed rows are read-only and never sync; only `custom` rows are user data.
class Exercises extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get source => textEnum<ExerciseSource>()();
  TextColumn get name => text()();
  TextColumn get trackingType => textEnum<TrackingType>()();
  TextColumn get loadClass => textEnum<LoadClass>()();
  TextColumn get muscleGroup => textEnum<MuscleGroup>()();
  TextColumn get primaryMuscles => text().map(const StringListConverter())();
  TextColumn get secondaryMuscles => text().map(const StringListConverter())();
  TextColumn get equipment => text().nullable()();
  TextColumn get mechanic => text().nullable()();
  TextColumn get level => text().nullable()();
  TextColumn get instructions => text().map(const StringListConverter())();

  /// Paths relative to the dataset's `exercises/` folder; fetched on demand.
  TextColumn get images => text().map(const StringListConverter())();

  /// Progression chain id (e.g. `l_sit`) and position in it, 1 = easiest.
  TextColumn get chain => text().nullable()();
  IntColumn get chainStep => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The user's own notes and settings for an exercise (seed or custom).
/// Keyed by exercise id: there is at most one row per exercise.
class ExerciseNotes extends Table with SyncColumns {
  TextColumn get exerciseId => text().references(Exercises, #id)();
  TextColumn get myCues => text().withDefault(const Constant(''))();
  TextColumn get commonMistakes => text().withDefault(const Constant(''))();
  TextColumn get loadClassOverride => textEnum<LoadClass>().nullable()();

  @override
  Set<Column> get primaryKey => {exerciseId};
}

/// Small key/value store for app bookkeeping, e.g. the seed version.
class AppMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(tables: [Exercises, ExerciseNotes, AppMeta])
class AppDatabase extends _$AppDatabase {
  /// Stored in the app's private support folder (on Windows under
  /// %APPDATA%, not the user's Documents).
  AppDatabase([QueryExecutor? executor])
    : super(
        executor ??
            driftDatabase(
              name: 'repforge',
              native: const DriftNativeOptions(
                databaseDirectory: getApplicationSupportDirectory,
              ),
            ),
      );

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    beforeOpen: (details) => customStatement('PRAGMA foreign_keys = ON'),
  );
}
