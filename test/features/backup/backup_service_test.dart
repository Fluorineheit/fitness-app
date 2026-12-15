import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/backup/data/backup_service.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/readiness/data/bodyweight_repository.dart';
import 'package:gym_tracker/features/readiness/domain/readiness.dart';
import 'package:gym_tracker/features/routines/data/routine_repository.dart';
import 'package:gym_tracker/features/workout/data/workout_repository.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';

void main() {
  late AppDatabase source;
  late AppDatabase target;
  final t = DateTime.utc(2026, 12, 14, 9);

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  Future<void> seedExercises(AppDatabase db) async {
    for (final (id, src) in [
      ('bench', ExerciseSource.dataset),
      ('row', ExerciseSource.dataset),
      ('my-press', ExerciseSource.custom),
    ]) {
      await db
          .into(db.exercises)
          .insert(
            ExercisesCompanion.insert(
              id: id,
              source: src,
              name: id,
              trackingType: TrackingType.weightReps,
              loadClass: LoadClass.heavy,
              muscleGroup: MuscleGroup.chest,
              primaryMuscles: const ['chest'],
              secondaryMuscles: const [],
              instructions: const ['Push.'],
              images: const [],
              equipment: const Value('barbell'),
              updatedAt: t,
            ),
          );
    }
  }

  /// Everything the backup covers, as raw rows, for comparing databases.
  Future<Map<String, List<Map<String, Object?>>>> dump(AppDatabase db) async {
    final out = <String, List<Map<String, Object?>>>{};
    for (final (table, where) in [
      ('exercises', " WHERE source = 'custom'"),
      ('exercise_notes', ''),
      ('routines', ''),
      ('routine_exercises', ''),
      ('workouts', ''),
      ('workout_exercises', ''),
      ('workout_sets', ''),
      ('bodyweights', ''),
    ]) {
      out[table] = [
        for (final r
            in await db
                .customSelect('SELECT * FROM $table$where ORDER BY 1')
                .get())
          r.data,
      ];
    }
    return out;
  }

  setUp(() async {
    source = AppDatabase(NativeDatabase.memory());
    target = AppDatabase(NativeDatabase.memory());
    await seedExercises(source);
    await seedExercises(target);
    // Target only has the bundled exercises, like a fresh install.
    await (target.delete(
      target.exercises,
    )..where((e) => e.id.equals('my-press'))).go();

    await source
        .into(source.exerciseNotes)
        .insert(
          ExerciseNotesCompanion.insert(
            exerciseId: 'bench',
            incrementKg: const Value(2.0),
            myCues: const Value('Elbows 45°'),
            updatedAt: t,
          ),
        );
    final routines = RoutineRepository(source, clock: () => t);
    final push = await routines.create('Push A');
    await routines.create('Pull A');
    await routines.addExercise(push, 'bench');
    await routines.addExercise(push, 'my-press');
    await routines.skip();

    final workouts = WorkoutRepository(source, clock: () => t);
    final w = await workouts.start(routineId: push);
    final view = (await workouts.loadWorkout(w))!;
    final first = view.exercises.first.sets.first;
    await workouts.updateSet(
      first.id,
      const SetValues(weightKg: 62.5, reps: 8),
    );
    await workouts.completeSet(first.id);
    await workouts.setRest(first.id, 175);
    await workouts.setRir(first.id, 2);
    await workouts.setWorkoutNote(w, 'Slept badly');
    await workouts.setReadiness(
      w,
      const Readiness(sleepHours: 5.5, sleepQuality: 2, energy: 3),
    );
    await BodyweightRepository(source, clock: () => t).log(72.4);
    await workouts.setExerciseNote(
      view.exercises.first.entry.id,
      'Shoulder ok',
    );
    await workouts.deleteSet(view.exercises.first.sets.last.id);
    await workouts.finish(w);
    await source
        .into(source.appMeta)
        .insert(AppMetaData(key: 'reminders', value: '{"days":[1]}'));
    await source
        .into(source.appMeta)
        .insert(AppMetaData(key: 'rest_period', value: 'device only'));
    await source
        .into(source.appMeta)
        .insert(AppMetaData(key: 'load_steps', value: '{"barbell":5}'));
  });

  tearDown(() async {
    await source.close();
    await target.close();
  });

  test('export then import into a fresh install copies everything', () async {
    final json = await BackupService(source, clock: () => t).exportJson();
    final result = await BackupService(target).import(json);

    expect(await dump(target), await dump(source));
    expect(result.updated, 0);
    expect(result.added, greaterThan(10));

    final meta = {
      for (final m in await target.select(target.appMeta).get()) m.key: m.value,
    };
    expect(meta['reminders'], '{"days":[1]}');
    expect(meta['rotation_next'], isNotNull);
    expect(meta['load_steps'], '{"barbell":5}');
    expect(meta.containsKey('rest_period'), isFalse, reason: 'device only');

    // The restored data works through the app's own reads.
    final history = await WorkoutRepository(target).loadHistory();
    expect(history.single.routineName, 'Push A');
    expect(
      (await RoutineRepository(target).loadRotation())!.next.routine.name,
      'Pull A',
    );
  });

  test('a backup from before RIR and weight steps still imports', () async {
    final file = jsonDecode(
      await BackupService(source).exportJson(),
    ) as Map<String, Object?>;
    final tables = file['tables'] as Map<String, Object?>;
    for (final (table, column) in [
      ('workout_sets', 'rir'),
      ('exercise_notes', 'increment_kg'),
    ]) {
      for (final row in tables[table] as List) {
        (row as Map<String, Object?>).remove(column);
      }
    }
    file['schemaVersion'] = 4;

    final result = await BackupService(target).import(jsonEncode(file));
    expect(result.added, greaterThan(10));
    final sets = await target.select(target.workoutSets).get();
    expect(sets.map((s) => s.rir), everyElement(isNull));
    final note = await target.select(target.exerciseNotes).getSingle();
    expect(note.incrementKg, isNull);
  });

  test('importing the same file again changes nothing', () async {
    final json = await BackupService(source).exportJson();
    await BackupService(target).import(json);
    final again = await BackupService(target).import(json);
    expect((again.added, again.updated), (0, 0));
  });

  test('newer rows win; older ones do not overwrite', () async {
    final json = await BackupService(source).exportJson();
    await BackupService(target).import(json);
    final routines = RoutineRepository(
      target,
      clock: () => t.add(const Duration(days: 1)),
    );
    final push = (await RoutineRepository(target).loadRoutines()).first;
    await routines.rename(push.routine.id, 'Push (edited here)');

    // The file's copy is older: the edit here stays.
    var result = await BackupService(target).import(json);
    expect(result.updated, 0);
    expect(
      (await RoutineRepository(target).loadRoutines()).first.routine.name,
      'Push (edited here)',
    );

    // A later edit on the other phone wins.
    await RoutineRepository(
      source,
      clock: () => t.add(const Duration(days: 2)),
    ).rename(push.routine.id, 'Push B');
    result = await BackupService(target)
        .import(await BackupService(source).exportJson());
    expect(result.updated, 1);
    expect(
      (await RoutineRepository(target).loadRoutines()).first.routine.name,
      'Push B',
    );
  });

  test('settings already here are kept', () async {
    await target
        .into(target.appMeta)
        .insert(AppMetaData(key: 'reminders', value: 'mine'));
    await BackupService(target)
        .import(await BackupService(source).exportJson());
    final mine = await (target.select(
      target.appMeta,
    )..where((m) => m.key.equals('reminders'))).getSingle();
    expect(mine.value, 'mine');
  });

  test('summary counts what the file holds', () {
    return BackupService(source).exportJson().then((json) {
      final s = BackupService(target).read(json);
      expect(s.workouts, 1);
      expect(s.routines, 2);
      expect(s.customExercises, 1);
      expect(s.exportedAt, isNotNull);
    });
  });

  group('refused files', () {
    for (final (name, json, message) in [
      ('not JSON', 'hello', 'not a Repforge backup'),
      ('other JSON', '{"a":1}', 'not a Repforge backup'),
      (
        'newer app version',
        jsonEncode({
          'app': 'repforge',
          'format': 1,
          'schemaVersion': 99,
          'tables': {},
        }),
        'newer version',
      ),
    ]) {
      test(name, () async {
        await expectLater(
          BackupService(target).import(json),
          throwsA(
            isA<BackupException>().having(
              (e) => e.message,
              'message',
              contains(message),
            ),
          ),
        );
      });
    }

    test('a row this app cannot take rolls everything back', () async {
      final file = jsonDecode(
        await BackupService(source).exportJson(),
      ) as Map<String, Object?>;
      final tables = file['tables'] as Map<String, Object?>;
      final entries = tables['workout_exercises'] as List;
      (entries.last as Map)['exercise_id'] = 'not-in-this-app';

      await expectLater(
        BackupService(target).import(jsonEncode(file)),
        throwsA(isA<BackupException>()),
      );
      final after = await dump(target);
      expect(after['routines'], isEmpty, reason: 'nothing was changed');
      expect(after['workouts'], isEmpty);
    });
  });

  test('file name has the date', () {
    expect(
      BackupService(source, clock: () => DateTime(2026, 3, 5)).fileName(),
      'repforge-backup-2026-03-05.json',
    );
  });
}
