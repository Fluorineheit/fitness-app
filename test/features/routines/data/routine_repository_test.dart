import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/routines/data/routine_repository.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';

void main() {
  late AppDatabase db;
  late RoutineRepository repo;
  final t = DateTime.utc(2026, 12, 14, 9);

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  Future<void> exercise(
    String id, {
    TrackingType type = TrackingType.weightReps,
    LoadClass load = LoadClass.heavy,
  }) => db
      .into(db.exercises)
      .insert(
        ExercisesCompanion.insert(
          id: id,
          source: ExerciseSource.dataset,
          name: id,
          trackingType: type,
          loadClass: load,
          muscleGroup: MuscleGroup.other,
          primaryMuscles: const [],
          secondaryMuscles: const [],
          instructions: const [],
          images: const [],
          updatedAt: t,
        ),
      );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = RoutineRepository(db, clock: () => t);
    await exercise('Bench');
    await exercise('Curl', load: LoadClass.light);
    await exercise('L-sit', type: TrackingType.hold);
  });

  tearDown(() => db.close());

  Future<List<String>> names() async => [
    for (final r in await repo.loadRoutines()) r.routine.name,
  ];

  test('new routines go to the end of the rotation', () async {
    await repo.create('Push A');
    await repo.create('  Pull A ');
    await repo.create('Legs');
    expect(await names(), ['Push A', 'Pull A', 'Legs']);
  });

  test('reorder sets the rotation order', () async {
    final a = await repo.create('A');
    final b = await repo.create('B');
    final c = await repo.create('C');
    await repo.reorder([c, a, b]);
    expect(await names(), ['C', 'A', 'B']);
  });

  test('rename and delete', () async {
    final a = await repo.create('A');
    final b = await repo.create('B');
    await repo.addExercise(b, 'Bench');
    await repo.rename(a, 'Push A');
    await repo.delete(b);
    expect(await names(), ['Push A']);
    expect(await repo.loadRoutine(b), isNull);
    final rows = await db.select(db.routineExercises).get();
    expect(rows.single.deletedAt, t, reason: 'items soft-deleted too');
    expect(rows.single.synced, isFalse);
  });

  test('added exercises get 3 sets and the default range', () async {
    final id = await repo.create('Push A');
    await repo.addExercise(id, 'Bench');
    await repo.addExercise(id, 'Curl');
    await repo.addExercise(id, 'L-sit');
    await repo.addExercise(id, 'Bench');

    final items = (await repo.loadRoutine(id))!.items;
    expect([for (final i in items) i.exercise.id], ['Bench', 'Curl', 'L-sit']);
    expect(
      [for (final i in items) i.summary],
      ['3 × 6–10 reps', '3 × 10–15 reps', '3 × 20–40 s'],
    );
  });

  test('a heavy / light override picks the range', () async {
    await db
        .into(db.exerciseNotes)
        .insert(
          ExerciseNotesCompanion.insert(
            exerciseId: 'Bench',
            loadClassOverride: const Value(LoadClass.light),
            updatedAt: t,
          ),
        );
    final id = await repo.create('Push A');
    await repo.addExercise(id, 'Bench');
    expect(
      (await repo.loadRoutine(id))!.items.single.range,
      const TargetRange(10, 15),
    );
  });

  test('updateItem keeps set counts in bounds', () async {
    final id = await repo.create('Push A');
    await repo.addExercise(id, 'Bench');
    final item = (await repo.loadRoutine(id))!.items.single.entry.id;

    await repo.updateItem(
      item,
      workingSets: 0,
      warmupSets: 9,
      range: const TargetRange(8, 12),
    );
    var entry = (await repo.loadRoutine(id))!.items.single;
    expect(entry.entry.workingSets, 1);
    expect(entry.entry.warmupSets, RoutineRepository.maxWarmupSets);
    expect(entry.summary, '1 × 8–12 reps · 5 warm-ups');

    await repo.updateItem(item, workingSets: 99, warmupSets: 1);
    entry = (await repo.loadRoutine(id))!.items.single;
    expect(entry.summary, '10 × 8–12 reps · 1 warm-up');
  });

  test('exercises can be reordered and removed', () async {
    final id = await repo.create('Push A');
    for (final e in ['Bench', 'Curl', 'L-sit']) {
      await repo.addExercise(id, e);
    }
    final ids = [
      for (final i in (await repo.loadRoutine(id))!.items) i.entry.id,
    ];
    await repo.reorderExercises([ids[2], ids[0], ids[1]]);
    await repo.removeExercise(ids[0]);

    final view = await repo.loadRoutine(id);
    expect([for (final i in view!.items) i.exercise.id], ['L-sit', 'Curl']);
    expect((await repo.loadRoutines()).single.exerciseNames, ['L-sit', 'Curl']);
  });

  test('a removed exercise can be added again', () async {
    final id = await repo.create('Push A');
    await repo.addExercise(id, 'Bench');
    await repo.removeExercise(
      (await repo.loadRoutine(id))!.items.single.entry.id,
    );
    await repo.addExercise(id, 'Bench');
    expect((await repo.loadRoutine(id))!.items, hasLength(1));
  });

  group('rotation', () {
    Future<String?> next() async =>
        (await repo.loadRotation())?.next.routine.name;
    Future<String?> then() async =>
        (await repo.loadRotation())?.then.routine.name;

    test('none without routines', () async {
      expect(await repo.loadRotation(), isNull);
    });

    test('starts at the first routine', () async {
      await repo.create('Push A');
      await repo.create('Pull A');
      expect(await next(), 'Push A');
      expect(await then(), 'Pull A');
    });

    test('skip moves on and wraps around', () async {
      for (final n in ['Push A', 'Pull A', 'Legs']) {
        await repo.create(n);
      }
      await repo.skip();
      expect(await next(), 'Pull A');
      await repo.skip();
      await repo.skip();
      expect(await next(), 'Push A');
    });

    test('advancePast follows the finished routine', () async {
      await repo.create('Push A');
      final pull = await repo.create('Pull A');
      await repo.create('Legs');
      await repo.advancePast(pull);
      expect(await next(), 'Legs');
    });

    test('next stays on the same routine when the order changes', () async {
      final a = await repo.create('A');
      final b = await repo.create('B');
      final c = await repo.create('C');
      await repo.skip();
      await repo.reorder([b, c, a]);
      expect(await next(), 'B');
      expect(await then(), 'C');
    });

    test('deleting the next routine falls back to the first', () async {
      await repo.create('A');
      final b = await repo.create('B');
      await repo.skip();
      await repo.delete(b);
      expect(await next(), 'A');
      expect(await then(), 'A', reason: 'only one left');
    });
  });
}
