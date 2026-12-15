import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/db/app_database.dart';
import '../../exercises/domain/exercise_classification.dart';
import '../../workout/domain/set_rules.dart';
import '../domain/rotation.dart';

/// One exercise of a routine with its target.
class RoutineItem {
  const RoutineItem({required this.entry, required this.exercise});

  final RoutineExercise entry;
  final Exercise exercise;

  TrackingType get type => exercise.trackingType;
  TargetRange get range => TargetRange(entry.targetMin, entry.targetMax);

  /// "3 × 8–12 reps · 1 warm-up".
  String get summary {
    final warmups = entry.warmupSets;
    return '${entry.workingSets} × ${range.format(type)}'
        '${warmups == 0 ? '' : ' · $warmups warm-up${warmups == 1 ? '' : 's'}'}';
  }
}

class RoutineView {
  const RoutineView({required this.routine, required this.items});

  final Routine routine;
  final List<RoutineItem> items;
}

class RoutineSummary {
  const RoutineSummary({required this.routine, required this.exerciseNames});

  final Routine routine;
  final List<String> exerciseNames;
}

/// Where the rotation stands: the routine to do [next], and the one after
/// it ([then], the same routine when there is only one).
class RotationView {
  const RotationView({required this.next, required this.then});

  final RoutineSummary next;
  final RoutineSummary then;
}

/// Routines in rotation order and their exercises. Every write stamps
/// `updatedAt` and clears `synced`; removals are soft deletes (DESIGN.md ›
/// Data model rules).
class RoutineRepository {
  RoutineRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;
  static const _uuid = Uuid();

  /// AppMeta key holding the id of the routine to do next.
  static const nextKey = 'rotation_next';

  static const defaultWorkingSets = 3;
  static const maxWorkingSets = 10;
  static const maxWarmupSets = 5;

  DateTime get _now => _clock().toUtc();

  // ---- reads ---------------------------------------------------------------

  Stream<List<RoutineSummary>> watchRoutines() => _watch(loadRoutines);

  Stream<RoutineView?> watchRoutine(String id) => _watch(() => loadRoutine(id));

  Stream<RotationView?> watchRotation() => _watch(loadRotation);

  /// Null when there are no routines.
  Future<RotationView?> loadRotation() async {
    final routines = await loadRoutines();
    final order = [for (final r in routines) r.routine.id];
    final next = Rotation.next(order, await _pointer());
    if (next == null) return null;
    RoutineSummary byId(String id) =>
        routines.firstWhere((r) => r.routine.id == id);
    return RotationView(
      next: byId(next),
      then: byId(Rotation.after(order, next)!),
    );
  }

  /// Routines in rotation order with their exercise names.
  Future<List<RoutineSummary>> loadRoutines() async {
    final routines =
        await (_db.select(_db.routines)
              ..where((r) => r.deletedAt.isNull())
              ..orderBy([(r) => OrderingTerm.asc(r.position)]))
            .get();
    final rows =
        await (_db.select(_db.routineExercises).join([
                innerJoin(
                  _db.exercises,
                  _db.exercises.id.equalsExp(_db.routineExercises.exerciseId),
                ),
              ])
              ..where(
                _db.routineExercises.routineId.isIn([
                      for (final r in routines) r.id,
                    ]) &
                    _db.routineExercises.deletedAt.isNull(),
              )
              ..orderBy([OrderingTerm.asc(_db.routineExercises.position)]))
            .get();
    final names = <String, List<String>>{};
    for (final r in rows) {
      names
          .putIfAbsent(r.readTable(_db.routineExercises).routineId, () => [])
          .add(r.readTable(_db.exercises).name);
    }
    return [
      for (final r in routines)
        RoutineSummary(routine: r, exerciseNames: names[r.id] ?? const []),
    ];
  }

  Future<RoutineView?> loadRoutine(String id) async {
    final routine = await (_db.select(
      _db.routines,
    )..where((r) => r.id.equals(id) & r.deletedAt.isNull())).getSingleOrNull();
    if (routine == null) return null;
    final rows =
        await (_db.select(_db.routineExercises).join([
                innerJoin(
                  _db.exercises,
                  _db.exercises.id.equalsExp(_db.routineExercises.exerciseId),
                ),
              ])
              ..where(
                _db.routineExercises.routineId.equals(id) &
                    _db.routineExercises.deletedAt.isNull(),
              )
              ..orderBy([OrderingTerm.asc(_db.routineExercises.position)]))
            .get();
    return RoutineView(
      routine: routine,
      items: [
        for (final r in rows)
          RoutineItem(
            entry: r.readTable(_db.routineExercises),
            exercise: r.readTable(_db.exercises),
          ),
      ],
    );
  }

  // ---- routines ------------------------------------------------------------

  /// Adds a routine at the end of the rotation. Returns its id.
  Future<String> create(String name) => _db.transaction(() async {
    final top = _db.routines.position.max();
    final last = await (_db.selectOnly(
      _db.routines,
    )..addColumns([top])).map((r) => r.read(top)).getSingle();
    final id = _uuid.v4();
    await _db
        .into(_db.routines)
        .insert(
          RoutinesCompanion.insert(
            id: id,
            name: name.trim(),
            position: (last ?? -1) + 1,
            updatedAt: _now,
          ),
        );
    return id;
  });

  Future<void> rename(String id, String name) =>
      (_db.update(_db.routines)..where((r) => r.id.equals(id))).write(
        RoutinesCompanion(
          name: Value(name.trim()),
          updatedAt: Value(_now),
          synced: const Value(false),
        ),
      );

  /// Removes the routine and its exercises. Past workouts are kept.
  Future<void> delete(String id) => _db.transaction(() async {
    await (_db.update(_db.routineExercises)
          ..where((e) => e.routineId.equals(id) & e.deletedAt.isNull()))
        .write(_deletedItem());
    await (_db.update(_db.routines)..where((r) => r.id.equals(id))).write(
      RoutinesCompanion(
        deletedAt: Value(_now),
        updatedAt: Value(_now),
        synced: const Value(false),
      ),
    );
  });

  /// Sets the rotation order: [ids] first to last.
  Future<void> reorder(List<String> ids) => _db.transaction(() async {
    for (final (i, id) in ids.indexed) {
      await (_db.update(_db.routines)..where((r) => r.id.equals(id))).write(
        RoutinesCompanion(
          position: Value(i),
          updatedAt: Value(_now),
          synced: const Value(false),
        ),
      );
    }
  });

  // ---- rotation ------------------------------------------------------------

  /// Moves on without training: the routine after the current next one.
  Future<void> skip() => _db.transaction(() async {
    final order = await _order();
    final next = Rotation.next(order, await _pointer());
    if (next != null) await _setPointer(Rotation.after(order, next)!);
  });

  /// After finishing [routineId]: the routine after it is next.
  Future<void> advancePast(String routineId) => _db.transaction(() async {
    final then = Rotation.after(await _order(), routineId);
    if (then != null) await _setPointer(then);
  });

  Future<List<String>> _order() async => [
    for (final r
        in await (_db.select(_db.routines)
              ..where((r) => r.deletedAt.isNull())
              ..orderBy([(r) => OrderingTerm.asc(r.position)]))
            .get())
      r.id,
  ];

  Future<String?> _pointer() async => (await (_db.select(
    _db.appMeta,
  )..where((m) => m.key.equals(nextKey))).getSingleOrNull())?.value;

  Future<void> _setPointer(String routineId) => _db
      .into(_db.appMeta)
      .insertOnConflictUpdate(
        AppMetaCompanion.insert(key: nextKey, value: routineId),
      );

  // ---- exercises -----------------------------------------------------------

  /// Adds an exercise at the end with 3 working sets and the default range
  /// for its type and heavy / light class. Does nothing if the routine
  /// already has it.
  Future<void> addExercise(String routineId, String exerciseId) =>
      _db.transaction(() async {
        final existing = await (_db.select(
          _db.routineExercises,
        )..where((e) => e.routineId.equals(routineId))).get();
        if (existing.any(
          (e) => e.exerciseId == exerciseId && e.deletedAt == null,
        )) {
          return;
        }
        final row = await (_db.select(_db.exercises).join([
          leftOuterJoin(
            _db.exerciseNotes,
            _db.exerciseNotes.exerciseId.equalsExp(_db.exercises.id),
          ),
        ])..where(_db.exercises.id.equals(exerciseId))).getSingle();
        final exercise = row.readTable(_db.exercises);
        final range = TargetRange.defaults(
          exercise.trackingType,
          row.readTableOrNull(_db.exerciseNotes)?.loadClassOverride ??
              exercise.loadClass,
        );
        final position = existing.fold(
          -1,
          (m, e) => e.position > m ? e.position : m,
        );
        await _db
            .into(_db.routineExercises)
            .insert(
              RoutineExercisesCompanion.insert(
                id: _uuid.v4(),
                routineId: routineId,
                exerciseId: exerciseId,
                position: position + 1,
                workingSets: defaultWorkingSets,
                targetMin: range.min,
                targetMax: range.max,
                updatedAt: _now,
              ),
            );
      });

  /// Changes an exercise's target. Set counts are kept within 1–10 working
  /// and 0–5 warm-up sets.
  Future<void> updateItem(
    String itemId, {
    int? workingSets,
    int? warmupSets,
    TargetRange? range,
  }) => (_db.update(_db.routineExercises)..where((e) => e.id.equals(itemId)))
      .write(
        RoutineExercisesCompanion(
          workingSets: workingSets == null
              ? const Value.absent()
              : Value(workingSets.clamp(1, maxWorkingSets)),
          warmupSets: warmupSets == null
              ? const Value.absent()
              : Value(warmupSets.clamp(0, maxWarmupSets)),
          targetMin: range == null ? const Value.absent() : Value(range.min),
          targetMax: range == null ? const Value.absent() : Value(range.max),
          updatedAt: Value(_now),
          synced: const Value(false),
        ),
      );

  /// Puts [toExerciseId] in place of [fromExerciseId] in a routine, keeping
  /// its place, set counts and target (moving up a calisthenics variation).
  /// Does nothing if the routine already has [toExerciseId].
  Future<void> replaceExercise(
    String routineId,
    String fromExerciseId,
    String toExerciseId,
  ) => _db.transaction(() async {
    final items =
        await (_db.select(_db.routineExercises)..where(
              (e) => e.routineId.equals(routineId) & e.deletedAt.isNull(),
            ))
            .get();
    if (items.any((e) => e.exerciseId == toExerciseId)) return;
    await (_db.update(_db.routineExercises)..where(
          (e) =>
              e.routineId.equals(routineId) &
              e.exerciseId.equals(fromExerciseId) &
              e.deletedAt.isNull(),
        ))
        .write(
          RoutineExercisesCompanion(
            exerciseId: Value(toExerciseId),
            updatedAt: Value(_now),
            synced: const Value(false),
          ),
        );
  });

  Future<void> removeExercise(String itemId) => (_db.update(
    _db.routineExercises,
  )..where((e) => e.id.equals(itemId))).write(_deletedItem());

  /// Sets the exercise order of a routine: [itemIds] first to last.
  Future<void> reorderExercises(List<String> itemIds) =>
      _db.transaction(() async {
        for (final (i, id) in itemIds.indexed) {
          await (_db.update(
            _db.routineExercises,
          )..where((e) => e.id.equals(id))).write(
            RoutineExercisesCompanion(
              position: Value(i),
              updatedAt: Value(_now),
              synced: const Value(false),
            ),
          );
        }
      });

  // ---- helpers -------------------------------------------------------------

  /// Re-runs [load] whenever a routine table changes.
  Stream<T> _watch<T>(Future<T> Function() load) async* {
    yield await load();
    yield* _db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            _db.routines,
            _db.routineExercises,
            _db.appMeta,
          ]),
        )
        .asyncMap((_) => load());
  }

  RoutineExercisesCompanion _deletedItem() => RoutineExercisesCompanion(
    deletedAt: Value(_now),
    updatedAt: Value(_now),
    synced: const Value(false),
  );
}
