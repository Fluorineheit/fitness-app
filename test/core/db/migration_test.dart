import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';

void main() {
  late Directory dir;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() => dir = Directory.systemTemp.createTempSync('repforge_migration'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Set<String>> columns(AppDatabase db, String table) async => {
    for (final r in await db.customSelect('PRAGMA table_info($table)').get())
      r.read<String>('name'),
  };

  test('v4 → v5 adds RIR and the weight step and keeps the data', () async {
    final file = File('${dir.path}/repforge.sqlite');

    // Build a v4 database: today's schema without the v5 columns.
    var db = AppDatabase(NativeDatabase(file));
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
    await db.customStatement('ALTER TABLE workout_sets DROP COLUMN rir');
    await db.customStatement(
      'ALTER TABLE exercise_notes DROP COLUMN increment_kg',
    );
    await db.customStatement('PRAGMA user_version = 4');
    expect(await columns(db, 'workout_sets'), isNot(contains('rir')));
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await columns(db, 'workout_sets'), contains('rir'));
    expect(await columns(db, 'exercise_notes'), contains('increment_kg'));
    final note = await db.select(db.exerciseNotes).getSingle();
    expect(note.myCues, 'Elbows in');
    expect(note.incrementKg, isNull);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 5);
  });
}
