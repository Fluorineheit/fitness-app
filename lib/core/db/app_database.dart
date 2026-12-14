import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/exercises/domain/exercise_classification.dart';
import '../../features/workout/domain/set_rules.dart';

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

/// One training session. `finishedAt == null` means it is still in progress;
/// there is at most one of those (not deleted) at a time.
class Workouts extends Table with SyncColumns {
  TextColumn get id => text()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get finishedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// An exercise as done in one workout, in the order it was added.
class WorkoutExercises extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get workoutId => text().references(Workouts, #id)();
  TextColumn get exerciseId => text().references(Exercises, #id)();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One set. Which value columns are used depends on the exercise's
/// [TrackingType]: weight × reps, bodyweight reps with `weightKg` as added
/// (+) or assisted (−) load, or a hold in `seconds`.
/// `completedAt == null` means the set is planned but not done yet.
class WorkoutSets extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get workoutExerciseId =>
      text().references(WorkoutExercises, #id)();

  /// Creation order; warm-up sets are listed before working sets.
  IntColumn get position => integer()();
  TextColumn get kind => textEnum<SetKind>()();
  RealColumn get weightKg => real().nullable()();
  IntColumn get reps => integer().nullable()();
  IntColumn get seconds => integer().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();

  /// Rest actually taken after this set: from its Done until Skip, or the
  /// full timer if it ran out. Null if no rest timer ran.
  IntColumn get restSeconds => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Small key/value store for app bookkeeping, e.g. the seed version.
class AppMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    Exercises,
    ExerciseNotes,
    Workouts,
    WorkoutExercises,
    WorkoutSets,
    AppMeta,
  ],
)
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
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(workouts);
        await m.createTable(workoutExercises);
        await m.createTable(workoutSets);
      }
    },
    beforeOpen: (details) => customStatement('PRAGMA foreign_keys = ON'),
  );
}
