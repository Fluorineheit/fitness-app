import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/workout/data/workout_repository.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';

void main() {
  late AppDatabase db;
  late WorkoutRepository repo;
  late DateTime now;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 1, 18);
    repo = WorkoutRepository(
      db,
      clock: () => now = now.add(const Duration(minutes: 1)),
    );
    for (final (id, type, equipment) in [
      ('bench', TrackingType.weightReps, 'barbell'),
      ('pullup', TrackingType.bodyweightReps, 'body only'),
    ]) {
      await db
          .into(db.exercises)
          .insert(
            ExercisesCompanion.insert(
              id: id,
              source: ExerciseSource.dataset,
              name: id,
              trackingType: type,
              loadClass: LoadClass.heavy,
              muscleGroup: MuscleGroup.other,
              primaryMuscles: const [],
              secondaryMuscles: const [],
              instructions: const [],
              images: const [],
              equipment: Value(equipment),
              updatedAt: now,
            ),
          );
    }
  });

  tearDown(() => db.close());

  Future<WorkoutExerciseView> only(String workoutId) async =>
      (await repo.loadWorkout(workoutId))!.exercises.single;

  test('start resumes the workout in progress', () async {
    final a = await repo.start();
    expect(await repo.start(), a);
    await repo.finish(a);
    expect(await repo.start(), isNot(a));
  });

  test('a new exercise gets 3 default working sets', () async {
    final w = await repo.start();
    await repo.addExercise(w, 'bench');
    final e = await only(w);
    expect(
      e.sets.map((s) => s.values),
      List.filled(3, const SetValues(weightKg: 20, reps: 8)),
    );
    expect(e.lastSets, isEmpty);
  });

  test('done with a new weight carries it to later working sets', () async {
    final w = await repo.start();
    await repo.addExercise(w, 'bench');
    await repo.addSet((await only(w)).entry.id, SetKind.warmup);
    var e = await only(w);
    expect(e.sets.first.kind, SetKind.warmup, reason: 'warm-ups listed first');

    final firstWorking = e.sets[1];
    await repo.updateSet(
      firstWorking.id,
      const SetValues(weightKg: 60, reps: 8),
    );
    await repo.completeSet(firstWorking.id);

    e = await only(w);
    expect(e.sets[0].weightKg, 20, reason: 'warm-up untouched');
    expect(e.sets[1].isDone, isTrue);
    expect([e.sets[2].weightKg, e.sets[3].weightKg], [60, 60]);
    expect(e.current?.id, e.sets[0].id, reason: 'the open warm-up comes first');
  });

  test(
    'finish drops open sets and empty exercises; history counts working sets',
    () async {
      final w = await repo.start();
      await repo.addExercise(w, 'bench');
      await repo.addExercise(w, 'pullup');
      final bench = (await repo.loadWorkout(w))!.exercises.first;
      await repo.addSet(bench.entry.id, SetKind.warmup);
      for (final s in (await repo.loadWorkout(
        w,
      ))!.exercises.first.sets.take(3)) {
        await repo.completeSet(s.id); // the warm-up and two working sets
      }

      await repo.finish(w);

      final view = (await repo.loadWorkout(w))!;
      expect(view.workout.finishedAt, isNotNull);
      expect(view.exercises.map((e) => e.exercise.id), ['bench']);
      expect(view.openSets, 0);
      expect(view.doneSets, 3);

      final history = await repo.loadHistory();
      expect(history.single.workingSets, 2);
      expect(history.single.exerciseNames, ['bench']);
    },
  );

  test('the next session shows and copies the last one', () async {
    final first = await repo.start();
    await repo.addExercise(first, 'bench');
    for (final (i, s) in (await only(first)).sets.indexed) {
      await repo.updateSet(s.id, SetValues(weightKg: 60, reps: 8 - i));
      if (i < 2) await repo.completeSet(s.id);
    }
    await repo.finish(first);

    final second = await repo.start();
    await repo.addExercise(second, 'bench');
    final e = await only(second);
    expect(e.lastSets.map((s) => s.values), [
      const SetValues(weightKg: 60, reps: 8),
      const SetValues(weightKg: 60, reps: 7),
    ]);
    expect(e.sets.length, 2, reason: 'as many sets as last time');
    expect(e.sets.map((s) => s.reps), [8, 7]);
  });

  test('the same exercise cannot be added twice, unless removed', () async {
    final w = await repo.start();
    await repo.addExercise(w, 'bench');
    await repo.addExercise(w, 'bench');
    expect((await repo.loadWorkout(w))!.exercises, hasLength(1));

    await repo.removeExercise((await only(w)).entry.id);
    await repo.addExercise(w, 'bench');
    expect((await repo.loadWorkout(w))!.exercises, hasLength(1));
  });

  test('discard removes the workout from active and history', () async {
    final w = await repo.start();
    await repo.addExercise(w, 'bench');
    await repo.completeSet((await only(w)).sets.first.id);
    await repo.discard(w);

    expect(await repo.loadWorkout(w), isNull);
    expect(await repo.watchActive().first, isNull);
    expect(await repo.loadHistory(), isEmpty);
  });

  test('watchWorkout emits again after a change', () async {
    final w = await repo.start();
    final emissions = repo.watchWorkout(w).take(2).toList();
    await Future<void>.delayed(Duration.zero);
    await repo.addExercise(w, 'pullup');
    final seen = await emissions;
    expect(seen.first!.exercises, isEmpty);
    expect(
      seen.last!.exercises.single.sets.first.values,
      const SetValues(weightKg: 0, reps: 8),
    );
  });
}
