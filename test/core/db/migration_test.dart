import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';

/// Columns added after each schema version, newest last.
const _addedIn = {
  5: [('workout_sets', 'rir'), ('exercise_notes', 'increment_kg')],
  6: [('workouts', 'note'), ('workout_exercises', 'note')],
  7: [
    ('workouts', 'sleep_hours'),
    ('workouts', 'sleep_quality'),
    ('workouts', 'energy'),
  ],
  8: [('exercises', 'category')],
};

void main() {
  late Directory dir;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() => dir = Directory.systemTemp.createTempSync('repforge_migration'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Set<String>> columns(AppDatabase db, String table) async => {
    for (final r in await db.customSelect('PRAGMA table_info($table)').get())
      r.read<String>('name'),
  };

  /// A database file at schema [version] (today's schema without the
  /// columns added since), holding one exercise with notes.
  Future<File> databaseAt(int version) async {
    final file = File('${dir.path}/repforge_v$version.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    final now = DateTime.utc(2026, 12, 14);
    await db
        .into(db.exercises)
        .insert(
          ExercisesCompanion.insert(
            id: 'bench',
            source: ExerciseSource.dataset,
            name: 'Bench',
            trackingType: TrackingType.weightReps,
            loadClass: LoadClass.heavy,
            muscleGroup: MuscleGroup.chest,
            primaryMuscles: const [],
            secondaryMuscles: const [],
            instructions: const [],
            images: const [],
            updatedAt: now,
          ),
        );
    await db
        .into(db.exerciseNotes)
        .insert(
          ExerciseNotesCompanion.insert(
            exerciseId: 'bench',
            myCues: const Value('Elbows in'),
            updatedAt: now,
          ),
        );
    for (final MapEntry(key: added, value: dropped) in _addedIn.entries) {
      if (added <= version) continue;
      for (final (table, column) in dropped) {
        await db.customStatement('ALTER TABLE $table DROP COLUMN $column');
      }
    }
    if (version < 7) await db.customStatement('DROP TABLE bodyweights');
    await db.customStatement('PRAGMA user_version = $version');
    await db.close();
    return file;
  }

  for (final from in [4, 5, 6, 7]) {
    test('v$from → v8 adds the newer columns and keeps the data', () async {
      final file = await databaseAt(from);
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);

      for (final (table, column) in _addedIn.values.expand((c) => c)) {
        expect(await columns(db, table), contains(column), reason: table);
      }
      final note = await db.select(db.exerciseNotes).getSingle();
      expect(note.myCues, 'Elbows in');
      expect(note.incrementKg, isNull);
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(await columns(db, 'bodyweights'), contains('kg'));
      expect(version.read<int>('user_version'), 8);
    });
  }
}
