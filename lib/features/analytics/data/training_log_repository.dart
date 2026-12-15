import 'package:drift/drift.dart';

import '../../../core/db/app_database.dart';
import '../../workout/domain/set_rules.dart';
import '../domain/training_log.dart';

/// Reads every done working set, oldest first, the workout in progress
/// included so a PR shows as soon as the set is done.
class TrainingLogRepository {
  TrainingLogRepository(this._db);

  final AppDatabase _db;

  Stream<List<LogEntry>> watch() => _query().watch();

  Future<List<LogEntry>> load() => _query().get();

  Selectable<LogEntry> _query() {
    final s = _db.workoutSets;
    final we = _db.workoutExercises;
    final w = _db.workouts;
    final e = _db.exercises;
    final query =
        _db.selectOnly(s).join([
            innerJoin(we, we.id.equalsExp(s.workoutExerciseId)),
            innerJoin(w, w.id.equalsExp(we.workoutId)),
            innerJoin(e, e.id.equalsExp(we.exerciseId)),
          ])
          ..addColumns([
            s.id,
            s.weightKg,
            s.reps,
            s.seconds,
            w.id,
            w.startedAt,
            e.id,
            e.name,
            e.trackingType,
            e.muscleGroup,
            e.category,
          ])
          ..where(
            s.deletedAt.isNull() &
                s.completedAt.isNotNull() &
                s.kind.equalsValue(SetKind.working) &
                we.deletedAt.isNull() &
                w.deletedAt.isNull(),
          )
          ..orderBy([
            OrderingTerm.asc(w.startedAt),
            OrderingTerm.asc(w.id),
            OrderingTerm.asc(we.position),
            OrderingTerm.asc(s.position),
          ]);
    return query.map(
      (r) => LogEntry(
        setId: r.read(s.id)!,
        workoutId: r.read(w.id)!,
        startedAt: r.read(w.startedAt)!.toLocal(),
        exerciseId: r.read(e.id)!,
        exerciseName: r.read(e.name)!,
        type: r.readWithConverter(e.trackingType)!,
        group: r.readWithConverter(e.muscleGroup)!,
        category: r.read(e.category),
        values: SetValues(
          weightKg: r.read(s.weightKg),
          reps: r.read(s.reps),
          seconds: r.read(s.seconds),
        ),
      ),
    );
  }
}
