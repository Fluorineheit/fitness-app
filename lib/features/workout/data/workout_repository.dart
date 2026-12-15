import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/db/app_database.dart';
import '../../exercises/domain/exercise_classification.dart';
import '../../readiness/domain/readiness.dart';
import '../../routines/data/routine_repository.dart';
import '../../settings/data/load_step_store.dart';
import '../domain/progression.dart';
import '../domain/rest_rules.dart';
import '../domain/set_rules.dart';

extension WorkoutReadinessX on Workout {
  Readiness get readiness => Readiness(
    sleepHours: sleepHours,
    sleepQuality: sleepQuality,
    energy: energy,
  );
}

extension WorkoutSetX on WorkoutSet {
  SetValues get values =>
      SetValues(weightKg: weightKg, reps: reps, seconds: seconds);
  bool get isDone => completedAt != null;
}

/// One exercise in a workout with its sets (warm-ups first), the working
/// sets from the last finished session that included it, and what the
/// progression engine suggests from the sessions before this workout.
class WorkoutExerciseView {
  const WorkoutExerciseView({
    required this.entry,
    required this.exercise,
    required this.sets,
    required this.lastSets,
    this.loadClassOverride,
    this.incrementKg,
    this.defaultStep,
    this.suggestion = Suggestion.none,
    this.nextVariation,
    this.lastNote,
  });

  /// Your note on this exercise from the last session that had it.
  final String? lastNote;

  final Suggestion suggestion;

  /// The next harder step of a calisthenics chain, when the suggestion is
  /// to move up to it.
  final Exercise? nextVariation;

  final WorkoutExercise entry;
  final Exercise exercise;

  /// Set on the exercise's form guide; null = the exercise default.
  final LoadClass? loadClassOverride;

  /// Heavy or light for the rest timer.
  LoadClass get loadClass => loadClassOverride ?? exercise.loadClass;

  /// Set on the exercise's form guide; null = the equipment default.
  final double? incrementKg;
  final List<WorkoutSet> sets;
  final List<WorkoutSet> lastSets;

  TrackingType get type => exercise.trackingType;

  /// The gym's step for this kind of equipment (Settings).
  final double? defaultStep;

  double get loadStep =>
      incrementKg ?? defaultStep ?? LoadStep.forEquipment(exercise.equipment);

  /// The routine's target per working set; null if added on the spot.
  TargetRange? get target => entry.targetMin == null || entry.targetMax == null
      ? null
      : TargetRange(entry.targetMin!, entry.targetMax!);

  /// The set the inline editor works on: the first one not done yet.
  WorkoutSet? get current {
    for (final s in sets) {
      if (!s.isDone) return s;
    }
    return null;
  }
}

class WorkoutView {
  const WorkoutView({
    required this.workout,
    required this.exercises,
    this.routineName,
  });

  final Workout workout;
  final List<WorkoutExerciseView> exercises;

  /// The routine it was started from (even if since deleted); null for an
  /// empty workout.
  final String? routineName;

  int get doneSets =>
      exercises.fold(0, (n, e) => n + e.sets.where((s) => s.isDone).length);
  int get openSets =>
      exercises.fold(0, (n, e) => n + e.sets.where((s) => !s.isDone).length);

  /// The set to do next: the next open set of [entryId]'s exercise, else
  /// the first open set of any exercise in list order.
  ({WorkoutExerciseView exercise, WorkoutSet set})? nextOpenSet(
    String entryId,
  ) {
    final ordered = [
      ...exercises.where((e) => e.entry.id == entryId),
      ...exercises.where((e) => e.entry.id != entryId),
    ];
    for (final e in ordered) {
      final open = e.current;
      if (open != null) return (exercise: e, set: open);
    }
    return null;
  }
}

class WorkoutSummary {
  const WorkoutSummary({
    required this.workout,
    required this.exerciseNames,
    required this.workingSets,
    this.routineName,
  });

  final Workout workout;
  final String? routineName;
  final List<String> exerciseNames;
  final int workingSets;

  Duration get duration =>
      (workout.finishedAt ?? workout.startedAt).difference(workout.startedAt);
}

/// Workouts, their exercises and sets. Every write stamps `updatedAt` and
/// clears `synced`; removals are soft deletes (DESIGN.md › Data model rules).
class WorkoutRepository {
  WorkoutRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;
  static const _uuid = Uuid();

  DateTime get _now => _clock().toUtc();

  // ---- reads ---------------------------------------------------------------

  Stream<Workout?> watchActive() =>
      (_db.select(_db.workouts)
            ..where((w) => w.finishedAt.isNull() & w.deletedAt.isNull())
            ..orderBy([(w) => OrderingTerm.desc(w.startedAt)])
            ..limit(1))
          .watchSingleOrNull();

  Stream<WorkoutView?> watchWorkout(String id) => _watch(() => loadWorkout(id));

  Stream<List<WorkoutSummary>> watchHistory() => _watch(loadHistory);

  Future<WorkoutView?> loadWorkout(String id) async {
    final workout = await (_db.select(
      _db.workouts,
    )..where((w) => w.id.equals(id) & w.deletedAt.isNull())).getSingleOrNull();
    if (workout == null) return null;

    final rows =
        await (_db.select(_db.workoutExercises).join([
                innerJoin(
                  _db.exercises,
                  _db.exercises.id.equalsExp(_db.workoutExercises.exerciseId),
                ),
                leftOuterJoin(
                  _db.exerciseNotes,
                  _db.exerciseNotes.exerciseId.equalsExp(
                    _db.workoutExercises.exerciseId,
                  ),
                ),
              ])
              ..where(
                _db.workoutExercises.workoutId.equals(id) &
                    _db.workoutExercises.deletedAt.isNull(),
              )
              ..orderBy([OrderingTerm.asc(_db.workoutExercises.position)]))
            .get();

    final entryIds = [
      for (final r in rows) r.readTable(_db.workoutExercises).id,
    ];
    final sets =
        await (_db.select(_db.workoutSets)..where(
              (s) => s.workoutExerciseId.isIn(entryIds) & s.deletedAt.isNull(),
            ))
            .get();

    final routine = workout.routineId == null
        ? null
        : await (_db.select(
            _db.routines,
          )..where((r) => r.id.equals(workout.routineId!))).getSingleOrNull();

    final steps = await LoadStepStore(_db).load();
    final plans = {
      for (final r in rows)
        r.readTable(_db.workoutExercises).id: await _plan(
          r.readTable(_db.exercises),
          r.readTableOrNull(_db.exerciseNotes),
          steps: steps,
          target: _target(r.readTable(_db.workoutExercises)),
          before: workout.startedAt,
        ),
    };

    return WorkoutView(
      workout: workout,
      routineName: routine?.name,
      exercises: [
        for (final r in rows)
          WorkoutExerciseView(
            entry: r.readTable(_db.workoutExercises),
            exercise: r.readTable(_db.exercises),
            loadClassOverride: r
                .readTableOrNull(_db.exerciseNotes)
                ?.loadClassOverride,
            incrementKg: r.readTableOrNull(_db.exerciseNotes)?.incrementKg,
            defaultStep: steps.forEquipment(
              r.readTable(_db.exercises).equipment,
            ),
            sets: _ordered(
              sets.where(
                (s) =>
                    s.workoutExerciseId == r.readTable(_db.workoutExercises).id,
              ),
            ),
            lastSets: plans[r.readTable(_db.workoutExercises).id]!.lastSets,
            suggestion: plans[r.readTable(_db.workoutExercises).id]!.suggestion,
            nextVariation: plans[r.readTable(_db.workoutExercises).id]!.next,
            lastNote: plans[r.readTable(_db.workoutExercises).id]!.lastNote,
          ),
      ],
    );
  }

  /// When the latest finished workout started; null if none yet.
  Future<DateTime?> lastFinishedStart() async =>
      (await (_db.select(_db.workouts)
                ..where((w) => w.finishedAt.isNotNull() & w.deletedAt.isNull())
                ..orderBy([(w) => OrderingTerm.desc(w.startedAt)])
                ..limit(1))
              .getSingleOrNull())
          ?.startedAt;

  Future<List<WorkoutSummary>> loadHistory() async {
    final workouts =
        await (_db.select(_db.workouts)
              ..where((w) => w.finishedAt.isNotNull() & w.deletedAt.isNull())
              ..orderBy([(w) => OrderingTerm.desc(w.startedAt)]))
            .get();
    final ids = [for (final w in workouts) w.id];

    final names = <String, List<String>>{};
    final entries =
        await (_db.select(_db.workoutExercises).join([
                innerJoin(
                  _db.exercises,
                  _db.exercises.id.equalsExp(_db.workoutExercises.exerciseId),
                ),
              ])
              ..where(
                _db.workoutExercises.workoutId.isIn(ids) &
                    _db.workoutExercises.deletedAt.isNull(),
              )
              ..orderBy([OrderingTerm.asc(_db.workoutExercises.position)]))
            .get();
    for (final r in entries) {
      names
          .putIfAbsent(r.readTable(_db.workoutExercises).workoutId, () => [])
          .add(r.readTable(_db.exercises).name);
    }

    final count = _db.workoutSets.id.count();
    final counts =
        await (_db.selectOnly(_db.workoutSets).join([
                innerJoin(
                  _db.workoutExercises,
                  _db.workoutExercises.id.equalsExp(
                    _db.workoutSets.workoutExerciseId,
                  ),
                ),
              ])
              ..addColumns([_db.workoutExercises.workoutId, count])
              ..where(
                _db.workoutExercises.workoutId.isIn(ids) &
                    _db.workoutExercises.deletedAt.isNull() &
                    _db.workoutSets.deletedAt.isNull() &
                    _db.workoutSets.completedAt.isNotNull() &
                    _db.workoutSets.kind.equalsValue(SetKind.working),
              )
              ..groupBy([_db.workoutExercises.workoutId]))
            .get();
    final setsByWorkout = {
      for (final r in counts)
        r.read(_db.workoutExercises.workoutId)!: r.read(count)!,
    };

    final routineNames = {
      for (final r
          in await (_db.select(_db.routines)..where(
                (r) => r.id.isIn([
                  for (final w in workouts)
                    if (w.routineId != null) w.routineId!,
                ]),
              ))
              .get())
        r.id: r.name,
    };

    return [
      for (final w in workouts)
        WorkoutSummary(
          workout: w,
          routineName: routineNames[w.routineId],
          exerciseNames: names[w.id] ?? const [],
          workingSets: setsByWorkout[w.id] ?? 0,
        ),
    ];
  }

  // ---- workout lifecycle ---------------------------------------------------

  /// Resumes the workout in progress if there is one. Otherwise starts a new
  /// one: empty, or filled from [routineId] with its exercises in order,
  /// their warm-up and working sets, and their targets. Returns its id.
  Future<String> start({String? routineId}) => _db.transaction(() async {
    final active =
        await (_db.select(_db.workouts)
              ..where((w) => w.finishedAt.isNull() & w.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    if (active != null) return active.id;
    final id = _uuid.v4();
    final startedAt = _now;
    await _db
        .into(_db.workouts)
        .insert(
          WorkoutsCompanion.insert(
            id: id,
            startedAt: startedAt,
            routineId: Value(routineId),
            updatedAt: startedAt,
          ),
        );
    if (routineId == null) return id;

    final routine = await RoutineRepository(_db).loadRoutine(routineId);
    for (final (i, item) in (routine?.items ?? const <RoutineItem>[]).indexed) {
      await _addEntry(
        workoutId: id,
        startedAt: startedAt,
        exercise: item.exercise,
        position: i,
        workingSets: item.entry.workingSets,
        warmupSets: item.entry.warmupSets,
        target: item.range,
      );
    }
    return id;
  });

  /// Drops sets that were never done and exercises left without any, then
  /// marks the workout finished. A routine workout moves the rotation on.
  Future<void> finish(String workoutId) => _db.transaction(() async {
    final view = await loadWorkout(workoutId);
    if (view == null) return;
    final routineId = view.workout.routineId;
    if (routineId != null) {
      await RoutineRepository(_db, clock: _clock).advancePast(routineId);
    }
    for (final e in view.exercises) {
      final open = [
        for (final s in e.sets)
          if (!s.isDone) s.id,
      ];
      if (open.length == e.sets.length) {
        await _softDeleteEntry(e.entry.id);
      } else if (open.isNotEmpty) {
        await (_db.update(
          _db.workoutSets,
        )..where((s) => s.id.isIn(open))).write(_deleted());
      }
    }
    await (_db.update(
      _db.workouts,
    )..where((w) => w.id.equals(workoutId))).write(
      WorkoutsCompanion(
        finishedAt: Value(_now),
        updatedAt: Value(_now),
        synced: const Value(false),
      ),
    );
  });

  /// Removes the workout with all its exercises and sets.
  Future<void> discard(String workoutId) => _db.transaction(() async {
    final entries = await (_db.select(
      _db.workoutExercises,
    )..where((e) => e.workoutId.equals(workoutId))).get();
    for (final e in entries) {
      await _softDeleteEntry(e.id);
    }
    await (_db.update(
      _db.workouts,
    )..where((w) => w.id.equals(workoutId))).write(
      WorkoutsCompanion(
        deletedAt: Value(_now),
        updatedAt: Value(_now),
        synced: const Value(false),
      ),
    );
  });

  // ---- exercises -----------------------------------------------------------

  /// Adds an exercise with as many working sets as last time (3 if new),
  /// pre-filled from that session. Does nothing if the workout already has
  /// it.
  Future<void> addExercise(String workoutId, String exerciseId) =>
      _db.transaction(() async {
        final already =
            await (_db.select(_db.workoutExercises)
                  ..where(
                    (e) =>
                        e.workoutId.equals(workoutId) &
                        e.exerciseId.equals(exerciseId) &
                        e.deletedAt.isNull(),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (already != null) return;

        final workout = await (_db.select(
          _db.workouts,
        )..where((w) => w.id.equals(workoutId))).getSingle();
        final exercise = await (_db.select(
          _db.exercises,
        )..where((e) => e.id.equals(exerciseId))).getSingle();

        final maxPosition = _db.workoutExercises.position.max();
        final top =
            await (_db.selectOnly(_db.workoutExercises)
                  ..addColumns([maxPosition])
                  ..where(_db.workoutExercises.workoutId.equals(workoutId)))
                .map((r) => r.read(maxPosition))
                .getSingle();

        await _addEntry(
          workoutId: workoutId,
          startedAt: workout.startedAt,
          exercise: exercise,
          position: (top ?? -1) + 1,
        );
      });

  /// Replaces an exercise for this session only, in the same place, with
  /// the same number of sets and the same target. Meant for exercises with
  /// nothing done yet; the routine itself is not changed.
  Future<void> swapExercise(String entryId, String exerciseId) =>
      _db.transaction(() async {
        final row = await (_db.select(_db.workoutExercises).join([
          innerJoin(
            _db.workouts,
            _db.workouts.id.equalsExp(_db.workoutExercises.workoutId),
          ),
        ])..where(_db.workoutExercises.id.equals(entryId))).getSingle();
        final old = row.readTable(_db.workoutExercises);
        final sets =
            await (_db.select(_db.workoutSets)..where(
                  (s) =>
                      s.workoutExerciseId.equals(entryId) &
                      s.deletedAt.isNull(),
                ))
                .get();
        final exercise = await (_db.select(
          _db.exercises,
        )..where((e) => e.id.equals(exerciseId))).getSingle();

        await _softDeleteEntry(entryId);
        await _addEntry(
          workoutId: old.workoutId,
          startedAt: row.readTable(_db.workouts).startedAt,
          exercise: exercise,
          position: old.position,
          workingSets: sets.where((s) => s.kind == SetKind.working).length,
          warmupSets: sets.where((s) => s.kind == SetKind.warmup).length,
          target: old.targetMin == null || old.targetMax == null
              ? null
              : TargetRange(old.targetMin!, old.targetMax!),
        );
      });

  /// Saves the readiness check-in on a workout.
  Future<void> setReadiness(String workoutId, Readiness r) =>
      (_db.update(_db.workouts)..where((w) => w.id.equals(workoutId))).write(
        WorkoutsCompanion(
          sleepHours: Value(r.sleepHours),
          sleepQuality: Value(r.sleepQuality),
          energy: Value(r.energy),
          updatedAt: Value(_now),
          synced: const Value(false),
        ),
      );

  /// The latest check-in on another workout, to start the next one from.
  Future<Readiness?> lastReadiness({String? except}) async {
    final w =
        await (_db.select(_db.workouts)
              ..where(
                (w) =>
                    w.sleepHours.isNotNull() &
                    w.deletedAt.isNull() &
                    (except == null
                        ? const Constant(true)
                        : w.id.equals(except).not()),
              )
              ..orderBy([(w) => OrderingTerm.desc(w.startedAt)])
              ..limit(1))
            .getSingleOrNull();
    return w?.readiness;
  }

  /// Saves the workout's note; blank clears it.
  Future<void> setWorkoutNote(String workoutId, String note) =>
      (_db.update(_db.workouts)..where((w) => w.id.equals(workoutId))).write(
        WorkoutsCompanion(
          note: Value(_blankToNull(note)),
          updatedAt: Value(_now),
          synced: const Value(false),
        ),
      );

  /// Saves the note on an exercise in a workout; blank clears it.
  Future<void> setExerciseNote(String entryId, String note) =>
      (_db.update(
        _db.workoutExercises,
      )..where((e) => e.id.equals(entryId))).write(
        WorkoutExercisesCompanion(
          note: Value(_blankToNull(note)),
          updatedAt: Value(_now),
          synced: const Value(false),
        ),
      );

  static String? _blankToNull(String text) =>
      text.trim().isEmpty ? null : text.trim();

  Future<void> removeExercise(String entryId) =>
      _db.transaction(() => _softDeleteEntry(entryId));

  // ---- sets ----------------------------------------------------------------

  /// Adds a set at the end of its kind, copying the previous set of that
  /// kind (see [SetPrefill.forNewSet]).
  Future<void> addSet(String entryId, SetKind kind) =>
      _db.transaction(() async {
        final row = await (_db.select(_db.workoutExercises).join([
          innerJoin(
            _db.exercises,
            _db.exercises.id.equalsExp(_db.workoutExercises.exerciseId),
          ),
          innerJoin(
            _db.workouts,
            _db.workouts.id.equalsExp(_db.workoutExercises.workoutId),
          ),
        ])..where(_db.workoutExercises.id.equals(entryId))).getSingle();
        final exercise = row.readTable(_db.exercises);
        final entry = row.readTable(_db.workoutExercises);

        final existing = await (_db.select(
          _db.workoutSets,
        )..where((s) => s.workoutExerciseId.equals(entryId))).get();
        final sameKind = _ordered(
          existing.where((s) => s.kind == kind && s.deletedAt == null),
        );
        final last = kind == SetKind.working
            ? [
                for (final s
                    in (await _history(
                          exercise.id,
                          before: row.readTable(_db.workouts).startedAt,
                          limit: 1,
                        )).firstOrNull?.sets ??
                        const <WorkoutSet>[])
                  s.values,
              ]
            : const <SetValues>[];

        final position = existing.fold(
          -1,
          (m, s) => s.position > m ? s.position : m,
        );
        await _insertSet(
          entryId,
          kind,
          position + 1,
          SetPrefill.forNewSet(
            type: exercise.trackingType,
            kind: kind,
            index: sameKind.length,
            lastSession: last,
            previousInSession: sameKind.lastOrNull?.values,
            equipment: exercise.equipment,
            loadStep:
                await _increment(exercise.id) ??
                (await LoadStepStore(
                  _db,
                ).load()).forEquipment(exercise.equipment),
            target: entry.targetMin == null || entry.targetMax == null
                ? null
                : TargetRange(entry.targetMin!, entry.targetMax!),
          ),
        );
      });

  Future<void> updateSet(String setId, SetValues values) =>
      (_db.update(_db.workoutSets)..where((s) => s.id.equals(setId))).write(
        WorkoutSetsCompanion(
          weightKg: Value(values.weightKg),
          reps: Value(values.reps),
          seconds: Value(values.seconds),
          updatedAt: Value(_now),
          synced: const Value(false),
        ),
      );

  /// Marks a set done. A working set passes its load on to the working sets
  /// after it that are not done yet, so changing the weight once is enough.
  Future<void> completeSet(String setId) => _db.transaction(() async {
    final set = await (_db.select(
      _db.workoutSets,
    )..where((s) => s.id.equals(setId))).getSingle();
    await (_db.update(_db.workoutSets)..where((s) => s.id.equals(setId))).write(
      WorkoutSetsCompanion(
        completedAt: Value(_now),
        updatedAt: Value(_now),
        synced: const Value(false),
      ),
    );
    if (set.kind != SetKind.working) return;
    await (_db.update(_db.workoutSets)..where(
          (s) =>
              s.workoutExerciseId.equals(set.workoutExerciseId) &
              s.kind.equalsValue(SetKind.working) &
              s.position.isBiggerThanValue(set.position) &
              s.completedAt.isNull() &
              s.deletedAt.isNull(),
        ))
        .write(
          WorkoutSetsCompanion(
            weightKg: Value(set.weightKg),
            updatedAt: Value(_now),
            synced: const Value(false),
          ),
        );
  });

  /// Saves the rest actually taken after a set (see `RestPeriod`).
  Future<void> setRest(String setId, int seconds) =>
      (_db.update(_db.workoutSets)..where((s) => s.id.equals(setId))).write(
        WorkoutSetsCompanion(
          restSeconds: Value(seconds),
          updatedAt: Value(_now),
          synced: const Value(false),
        ),
      );

  /// Saves the reps in reserve from the RIR prompt; null clears it.
  Future<void> setRir(String setId, int? rir) =>
      (_db.update(_db.workoutSets)..where((s) => s.id.equals(setId))).write(
        WorkoutSetsCompanion(
          rir: Value(rir),
          updatedAt: Value(_now),
          synced: const Value(false),
        ),
      );

  Future<void> uncompleteSet(String setId) =>
      (_db.update(_db.workoutSets)..where((s) => s.id.equals(setId))).write(
        WorkoutSetsCompanion(
          completedAt: const Value(null),
          updatedAt: Value(_now),
          synced: const Value(false),
        ),
      );

  Future<void> deleteSet(String setId) => (_db.update(
    _db.workoutSets,
  )..where((s) => s.id.equals(setId))).write(_deleted());

  // ---- helpers -------------------------------------------------------------

  /// Re-runs [load] whenever a workout table changes.
  Stream<T> _watch<T>(Future<T> Function() load) async* {
    yield await load();
    yield* _db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            _db.workouts,
            _db.workoutExercises,
            _db.workoutSets,
            // The gym's weight steps (Settings).
            _db.appMeta,
          ]),
        )
        .asyncMap((_) => load());
  }

  /// The latest finished sessions of [exerciseId] that started before
  /// [before] and have at least one done working set, newest first: each
  /// with its entry (for the target) and those sets in order.
  Future<List<({WorkoutExercise entry, List<WorkoutSet> sets})>> _history(
    String exerciseId, {
    required DateTime before,
    int limit = 2,
  }) async {
    final entries =
        await (_db.select(_db.workoutExercises).join([
                innerJoin(
                  _db.workouts,
                  _db.workouts.id.equalsExp(_db.workoutExercises.workoutId),
                ),
              ])
              ..where(
                _db.workoutExercises.exerciseId.equals(exerciseId) &
                    _db.workoutExercises.deletedAt.isNull() &
                    _db.workouts.deletedAt.isNull() &
                    _db.workouts.finishedAt.isNotNull() &
                    _db.workouts.startedAt.isSmallerThanValue(before),
              )
              ..orderBy([
                OrderingTerm.desc(_db.workouts.startedAt),
                OrderingTerm.desc(_db.workoutExercises.position),
              ])
              ..limit(limit + 8))
            .get();
    final out = <({WorkoutExercise entry, List<WorkoutSet> sets})>[];
    for (final r in entries) {
      final entry = r.readTable(_db.workoutExercises);
      final sets =
          await (_db.select(_db.workoutSets)
                ..where(
                  (s) => s.workoutExerciseId.equals(entry.id) & _doneWorking(s),
                )
                ..orderBy([(s) => OrderingTerm.asc(s.position)]))
              .get();
      if (sets.isEmpty) continue;
      out.add((entry: entry, sets: sets));
      if (out.length == limit) break;
    }
    return out;
  }

  /// Last session's sets and the progression suggestion for [exercise] in
  /// a workout that started at [before] (DESIGN.md › Progression engine).
  Future<
    ({
      List<WorkoutSet> lastSets,
      String? lastNote,
      Suggestion suggestion,
      Exercise? next,
    })
  >
  _plan(
    Exercise exercise,
    ExerciseNote? notes, {
    required LoadSteps steps,
    required TargetRange? target,
    required DateTime before,
  }) async {
    final history = await _history(exercise.id, before: before);
    final lastSets = history.firstOrNull?.sets ?? const <WorkoutSet>[];
    final lastNote = history.firstOrNull?.entry.note;
    if (target == null || history.isEmpty) {
      return (
        lastSets: lastSets,
        lastNote: lastNote,
        suggestion: Suggestion.none,
        next: null,
      );
    }
    final next = exercise.chain == null || exercise.chainStep == null
        ? null
        : await (_db.select(_db.exercises)
                ..where(
                  (e) =>
                      e.chain.equals(exercise.chain!) &
                      e.chainStep.equals(exercise.chainStep! + 1) &
                      e.deletedAt.isNull(),
                )
                ..limit(1))
              .getSingleOrNull();
    final type = exercise.trackingType;
    final step = notes?.incrementKg ?? steps.forEquipment(exercise.equipment);
    final suggestion = Progression.suggest(
      type: type,
      target: target,
      step: step,
      minLoad: type == TrackingType.weightReps ? step : 0,
      hasNextVariation: next != null,
      targetRest: RestRules.target(
        notes?.loadClassOverride ?? exercise.loadClass,
        SetKind.working,
      ),
      history: [
        for (final h in history)
          PastSession([
            for (final (i, s) in h.sets.indexed)
              LoggedSet(
                s.values,
                // The rest is saved on the set before; a warm-up's shorter
                // rest before the first working set does not count.
                restBeforeSeconds: i == 0 ? null : h.sets[i - 1].restSeconds,
                rir: s.rir,
              ),
          ], target: _target(h.entry)),
      ],
    );
    return (
      lastSets: lastSets,
      lastNote: lastNote,
      suggestion: suggestion,
      next: suggestion.kind == SuggestionKind.nextVariation ? next : null,
    );
  }

  static TargetRange? _target(WorkoutExercise e) =>
      e.targetMin == null || e.targetMax == null
      ? null
      : TargetRange(e.targetMin!, e.targetMax!);

  /// The exercise's notes row (weight step, heavy / light); null if none.
  Future<ExerciseNote?> _notes(String exerciseId) => (_db.select(
    _db.exerciseNotes,
  )..where((n) => n.exerciseId.equals(exerciseId))).getSingleOrNull();

  /// The exercise's own increment from its form guide; null = equipment's.
  Future<double?> _increment(String exerciseId) async =>
      (await (_db.select(
            _db.exerciseNotes,
          )..where((n) => n.exerciseId.equals(exerciseId))).getSingleOrNull())
          ?.incrementKg;

  Expression<bool> _doneWorking($WorkoutSetsTable s) =>
      s.deletedAt.isNull() &
      s.completedAt.isNotNull() &
      s.kind.equalsValue(SetKind.working);

  /// Warm-ups first, then working sets, each in creation order.
  static List<WorkoutSet> _ordered(Iterable<WorkoutSet> sets) =>
      sets.toList()..sort(
        (a, b) => a.kind != b.kind
            ? a.kind.index.compareTo(b.kind.index)
            : a.position.compareTo(b.position),
      );

  /// Adds [exercise] at [position] with its sets: [warmupSets] warm-ups, then
  /// [workingSets] working sets (default: as many as last time, or 3),
  /// pre-filled from the progression suggestion, else [SetPrefill.forNewSet].
  Future<void> _addEntry({
    required String workoutId,
    required DateTime startedAt,
    required Exercise exercise,
    required int position,
    int? workingSets,
    int warmupSets = 0,
    TargetRange? target,
  }) async {
    final notes = await _notes(exercise.id);
    final steps = await LoadStepStore(_db).load();
    final step = notes?.incrementKg ?? steps.forEquipment(exercise.equipment);
    final plan = await _plan(
      exercise,
      notes,
      steps: steps,
      target: target,
      before: startedAt,
    );
    final last = [for (final s in plan.lastSets) s.values];
    final entryId = _uuid.v4();
    await _db
        .into(_db.workoutExercises)
        .insert(
          WorkoutExercisesCompanion.insert(
            id: entryId,
            workoutId: workoutId,
            exerciseId: exercise.id,
            position: position,
            targetMin: Value(target?.min),
            targetMax: Value(target?.max),
            updatedAt: _now,
          ),
        );
    var setPosition = 0;
    SetValues? previous;
    for (var i = 0; i < warmupSets; i++) {
      previous = SetPrefill.forNewSet(
        type: exercise.trackingType,
        kind: SetKind.warmup,
        index: i,
        lastSession: const [],
        previousInSession: previous,
        equipment: exercise.equipment,
        loadStep: step,
      );
      await _insertSet(entryId, SetKind.warmup, setPosition++, previous);
    }
    final working = workingSets ?? SetPrefill.initialWorkingSets(last.length);
    for (var i = 0; i < working; i++) {
      await _insertSet(
        entryId,
        SetKind.working,
        setPosition++,
        // A new load (more weight, or a deload) for every set; otherwise
        // last session's sets one by one.
        plan.suggestion.values ??
            SetPrefill.forNewSet(
              type: exercise.trackingType,
              kind: SetKind.working,
              index: i,
              lastSession: last,
              equipment: exercise.equipment,
              loadStep: step,
              target: target,
            ),
      );
    }
  }

  Future<void> _insertSet(
    String entryId,
    SetKind kind,
    int position,
    SetValues values,
  ) => _db
      .into(_db.workoutSets)
      .insert(
        WorkoutSetsCompanion.insert(
          id: _uuid.v4(),
          workoutExerciseId: entryId,
          position: position,
          kind: kind,
          weightKg: Value(values.weightKg),
          reps: Value(values.reps),
          seconds: Value(values.seconds),
          updatedAt: _now,
        ),
      );

  Future<void> _softDeleteEntry(String entryId) async {
    await (_db.update(
      _db.workoutSets,
    )..where((s) => s.workoutExerciseId.equals(entryId))).write(_deleted());
    await (_db.update(
      _db.workoutExercises,
    )..where((e) => e.id.equals(entryId))).write(
      WorkoutExercisesCompanion(
        deletedAt: Value(_now),
        updatedAt: Value(_now),
        synced: const Value(false),
      ),
    );
  }

  WorkoutSetsCompanion _deleted() => WorkoutSetsCompanion(
    deletedAt: Value(_now),
    updatedAt: Value(_now),
    synced: const Value(false),
  );
}
