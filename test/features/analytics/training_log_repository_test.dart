import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/analytics/data/training_log_repository.dart';
import 'package:gym_tracker/features/exercises/data/exercise_repository.dart';
import 'package:gym_tracker/features/exercises/data/exercise_seeder.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/workout/data/workout_repository.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';

/// Against a real database seeded with the bundled exercises.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await ExerciseSeeder(db, rootBundle).run();
  });
  tearDown(() => db.close());

  Future<Exercise> named(String name) =>
      (db.select(db.exercises)..where((e) => e.name.equals(name))).getSingle();

  test('reads done working sets, oldest first, the open workout too', () async {
    var now = DateTime.utc(2026, 12, 1, 18);
    final repo = WorkoutRepository(
      db,
      clock: () => now = now.add(const Duration(minutes: 1)),
    );
    final plank = await named('Plank');
    final stretch = await named('All Fours Quad Stretch');

    final first = await repo.start();
    await repo.addExercise(first, stretch.id);
    var entry = (await repo.loadWorkout(first))!.exercises.single;
    await repo.addSet(entry.entry.id, SetKind.warmup);
    entry = (await repo.loadWorkout(first))!.exercises.single;
    await repo.completeSet(entry.sets[0].id); // the warm-up
    await repo.completeSet(entry.sets[1].id);
    await repo.finish(first);

    final discarded = await repo.start();
    await repo.addExercise(discarded, plank.id);
    entry = (await repo.loadWorkout(discarded))!.exercises.single;
    await repo.completeSet(entry.sets.first.id);
    await repo.discard(discarded);

    final open = await repo.start();
    await repo.addExercise(open, plank.id);
    entry = (await repo.loadWorkout(open))!.exercises.single;
    await repo.completeSet(entry.sets.first.id);

    final log = await TrainingLogRepository(db).load();
    expect(
      [for (final e in log) (e.workoutId, e.exerciseName, e.isHard)],
      [(first, stretch.name, false), (open, plank.name, true)],
    );
    expect(log.last.type, TrackingType.hold);
    expect(log.last.group, MuscleGroup.core);
    expect(log.last.values.seconds, entry.sets.first.seconds);
  });

  test('an older seed gets its categories; custom ones are kept', () async {
    final id = await ExerciseRepository(db).createCustom(
      name: 'My press',
      trackingType: TrackingType.weightReps,
      muscleGroup: MuscleGroup.chest,
      loadClass: LoadClass.heavy,
    );
    // Back to how a phone with seed version 1 looks after the migration.
    await db
        .update(db.exercises)
        .write(const ExercisesCompanion(category: Value(null)));
    await (db.update(db.appMeta)
          ..where((m) => m.key.equals('exercise_seed_version')))
        .write(const AppMetaCompanion(value: Value('1')));

    await ExerciseSeeder(db, rootBundle).run();
    expect((await named('90/90 Hamstring')).category, 'stretching');
    expect((await named('Plank')).category, 'strength');
    final custom = await named('My press');
    expect(custom.id, id);
    expect(custom.category, isNull);
  });
}
