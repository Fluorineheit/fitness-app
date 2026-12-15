import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/db/app_database.dart';
import '../../settings/data/load_step_store.dart';
import '../../workout/domain/set_rules.dart';
import '../domain/exercise_classification.dart';

/// What the library list is filtered by. `calisthenicsOnly` and `group` are
/// mutually exclusive chips in the UI.
class ExerciseFilter {
  const ExerciseFilter({
    this.query = '',
    this.group,
    this.calisthenicsOnly = false,
  });

  final String query;
  final MuscleGroup? group;
  final bool calisthenicsOnly;
}

/// One exercise with the user's notes and, for chained exercises, the whole
/// progression chain in order.
class ExerciseDetail {
  const ExerciseDetail({
    required this.exercise,
    required this.notes,
    required this.chain,
    this.defaultStep,
  });

  /// The gym's step for this kind of equipment (Settings).
  final double? defaultStep;

  final Exercise exercise;
  final ExerciseNote? notes;
  final List<Exercise> chain;

  LoadClass get loadClass => notes?.loadClassOverride ?? exercise.loadClass;

  /// The exercise's own increment, else its equipment's.
  double get increment =>
      notes?.incrementKg ??
      defaultStep ??
      LoadStep.forEquipment(exercise.equipment);
}

class ExerciseRepository {
  ExerciseRepository(this._db);

  final AppDatabase _db;

  Stream<List<Exercise>> watchExercises(ExerciseFilter filter) {
    final query = _db.select(_db.exercises)..where((e) => e.deletedAt.isNull());

    final text = filter.query.trim().toLowerCase();
    if (text.isNotEmpty) {
      query.where((e) => e.name.lower().like('%$text%'));
    }
    if (filter.calisthenicsOnly) {
      query
        ..where((e) => e.source.equalsValue(ExerciseSource.calisthenics))
        ..orderBy([
          (e) => OrderingTerm(expression: e.chain),
          (e) => OrderingTerm(expression: e.chainStep),
          (e) => OrderingTerm(expression: e.name),
        ]);
    } else {
      if (filter.group != null) {
        query.where((e) => e.muscleGroup.equalsValue(filter.group));
      }
      query.orderBy([(e) => OrderingTerm(expression: e.name)]);
    }
    return query.watch();
  }

  Stream<ExerciseDetail?> watchExercise(String id) {
    final joined = _db.select(_db.exercises).join([
      leftOuterJoin(
        _db.exerciseNotes,
        _db.exerciseNotes.exerciseId.equalsExp(_db.exercises.id),
      ),
    ])..where(_db.exercises.id.equals(id));

    return joined.watchSingleOrNull().asyncMap((row) async {
      if (row == null) return null;
      final exercise = row.readTable(_db.exercises);
      final chain = exercise.chain == null
          ? const <Exercise>[]
          : await (_db.select(_db.exercises)
                  ..where((e) => e.chain.equals(exercise.chain!))
                  ..orderBy([(e) => OrderingTerm(expression: e.chainStep)]))
                .get();
      return ExerciseDetail(
        exercise: exercise,
        notes: row.readTableOrNull(_db.exerciseNotes),
        chain: chain,
        defaultStep: (await LoadStepStore(
          _db,
        ).load()).forEquipment(exercise.equipment),
      );
    });
  }

  Future<void> saveCues(String exerciseId, String cues) => _upsertNotes(
    ExerciseNotesCompanion(myCues: Value(cues.trim())),
    exerciseId,
  );

  Future<void> saveMistakes(String exerciseId, String mistakes) => _upsertNotes(
    ExerciseNotesCompanion(commonMistakes: Value(mistakes.trim())),
    exerciseId,
  );

  /// `null` resets to the exercise's default (compound = heavy).
  Future<void> setLoadClass(String exerciseId, LoadClass? loadClass) =>
      _upsertNotes(
        ExerciseNotesCompanion(loadClassOverride: Value(loadClass)),
        exerciseId,
      );

  /// `null` resets to the equipment default.
  Future<void> setIncrement(String exerciseId, double? kg) =>
      _upsertNotes(ExerciseNotesCompanion(incrementKg: Value(kg)), exerciseId);

  Future<String> createCustom({
    required String name,
    required TrackingType trackingType,
    required MuscleGroup muscleGroup,
    required LoadClass loadClass,
  }) async {
    final id = const Uuid().v4();
    await _db
        .into(_db.exercises)
        .insert(
          ExercisesCompanion.insert(
            id: id,
            source: ExerciseSource.custom,
            name: name.trim(),
            trackingType: trackingType,
            loadClass: loadClass,
            muscleGroup: muscleGroup,
            primaryMuscles: const [],
            secondaryMuscles: const [],
            instructions: const [],
            images: const [],
            updatedAt: DateTime.now().toUtc(),
          ),
        );
    return id;
  }

  /// Inserts the notes row if missing, otherwise updates only the given
  /// fields, and marks it for the next sync.
  Future<void> _upsertNotes(ExerciseNotesCompanion changes, String exerciseId) {
    final row = changes.copyWith(
      exerciseId: Value(exerciseId),
      updatedAt: Value(DateTime.now().toUtc()),
      synced: const Value(false),
    );
    return _db.into(_db.exerciseNotes).insertOnConflictUpdate(row);
  }
}
