import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/routines/data/routine_repository.dart';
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

  group('routines', () {
    late RoutineRepository routines;
    late String push;
    late String pull;

    setUp(() async {
      routines = RoutineRepository(db, clock: () => now);
      await db
          .into(db.exercises)
          .insert(
            ExercisesCompanion.insert(
              id: 'lsit',
              source: ExerciseSource.dataset,
              name: 'lsit',
              trackingType: TrackingType.hold,
              loadClass: LoadClass.light,
              muscleGroup: MuscleGroup.other,
              primaryMuscles: const [],
              secondaryMuscles: const [],
              instructions: const [],
              images: const [],
              updatedAt: now,
            ),
          );
      push = await routines.create('Push A');
      pull = await routines.create('Pull A');
      for (final e in ['bench', 'lsit']) {
        await routines.addExercise(push, e);
      }
      final bench = (await routines.loadRoutine(push))!.items.first.entry.id;
      await routines.updateItem(
        bench,
        workingSets: 4,
        warmupSets: 2,
        range: const TargetRange(8, 12),
      );
    });

    test('starting a routine fills the workout from it', () async {
      final w = await repo.start(routineId: push);
      final view = (await repo.loadWorkout(w))!;
      expect(view.routineName, 'Push A');
      expect(
        [for (final e in view.exercises) e.exercise.id],
        ['bench', 'lsit'],
      );

      final bench = view.exercises.first;
      expect(bench.target, const TargetRange(8, 12));
      expect(
        [for (final s in bench.sets) s.kind],
        [...List.filled(2, SetKind.warmup), ...List.filled(4, SetKind.working)],
      );
      expect(
        bench.sets.where((s) => s.kind == SetKind.working).map((s) => s.values),
        List.filled(4, const SetValues(weightKg: 20, reps: 8)),
        reason: 'new exercise: reps at the bottom of the range',
      );

      final lsit = view.exercises.last;
      expect(lsit.target, const TargetRange(20, 40));
      expect(lsit.sets.map((s) => s.values.seconds), [20, 20, 20]);
    });

    test('last session beats the target for the prefill', () async {
      final first = await repo.start();
      await repo.addExercise(first, 'bench');
      final done = (await only(first)).sets.first;
      await repo.updateSet(done.id, const SetValues(weightKg: 60, reps: 11));
      await repo.completeSet(done.id);
      await repo.finish(first);

      final w = await repo.start(routineId: push);
      final bench = (await repo.loadWorkout(w))!.exercises.first;
      expect(
        bench.sets.where((s) => s.kind == SetKind.working).first.values,
        const SetValues(weightKg: 60, reps: 11),
      );
      expect(bench.lastSets, hasLength(1));
    });

    test('finishing moves the rotation on; discarding does not', () async {
      final a = await repo.start(routineId: push);
      await repo.discard(a);
      expect((await routines.loadRotation())!.next.routine.id, push);

      final b = await repo.start(routineId: push);
      final set = (await repo.loadWorkout(b))!.exercises.first.sets.first;
      await repo.completeSet(set.id);
      await repo.finish(b);
      expect((await routines.loadRotation())!.next.routine.id, pull);
      expect(
        (await repo.loadHistory()).single.routineName,
        'Push A',
        reason: 'history shows the routine',
      );
    });

    test('an empty workout leaves the rotation alone', () async {
      final w = await repo.start();
      await repo.addExercise(w, 'bench');
      await repo.completeSet((await only(w)).sets.first.id);
      await repo.finish(w);
      expect((await routines.loadRotation())!.next.routine.id, push);
    });

    test('swap keeps the place, set counts and target', () async {
      final w = await repo.start(routineId: push);
      final bench = (await repo.loadWorkout(w))!.exercises.first;
      await repo.swapExercise(bench.entry.id, 'pullup');

      final view = (await repo.loadWorkout(w))!;
      expect(
        [for (final e in view.exercises) e.exercise.id],
        ['pullup', 'lsit'],
      );
      final swapped = view.exercises.first;
      expect(swapped.target, const TargetRange(8, 12));
      expect(swapped.sets.where((s) => s.kind == SetKind.warmup), hasLength(2));
      expect(
        swapped.sets
            .where((s) => s.kind == SetKind.working)
            .map((s) => s.values),
        List.filled(4, const SetValues(weightKg: 0, reps: 8)),
      );
      expect(
        (await routines.loadRoutine(push))!.items.first.exercise.id,
        'bench',
        reason: 'the routine is unchanged',
      );
    });

    test('a set added to a routine exercise copies the previous one', () async {
      final w = await repo.start(routineId: push);
      final lsit = (await repo.loadWorkout(w))!.exercises.last;
      await repo.addSet(lsit.entry.id, SetKind.working);
      final after = (await repo.loadWorkout(w))!.exercises.last;
      expect(after.sets.map((s) => s.values.seconds), [20, 20, 20, 20]);
    });
  });
}
