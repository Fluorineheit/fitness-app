import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';

import '../../../core/db/app_database.dart';
import '../domain/exercise_classification.dart';

/// Loads the bundled exercise files into the database.
///
/// Runs on startup but only writes when [seedVersion] changes, so editing the
/// JSON assets and bumping the version updates seed rows in place. Custom
/// exercises and the user's notes are never touched.
class ExerciseSeeder {
  ExerciseSeeder(this._db, this._bundle);

  /// 2: exercise categories.
  static const seedVersion = 2;
  static const _metaKey = 'exercise_seed_version';

  final AppDatabase _db;
  final AssetBundle _bundle;

  Future<void> run() async {
    final stored = await (_db.select(
      _db.appMeta,
    )..where((m) => m.key.equals(_metaKey))).getSingleOrNull();
    if (stored?.value == '$seedVersion') return;

    final now = DateTime.now().toUtc();
    final dataset = jsonDecode(
      await _bundle.loadString('assets/data/exercises.json'),
    ) as List;
    final calisthenics = jsonDecode(
      await _bundle.loadString('assets/data/calisthenics.json'),
    ) as List;

    final rows = [
      for (final raw in dataset.cast<Map<String, dynamic>>())
        _datasetRow(raw, now),
      for (final raw in calisthenics.cast<Map<String, dynamic>>())
        _calisthenicsRow(raw, now),
    ];

    await _db.batch((batch) {
      batch.insertAllOnConflictUpdate(_db.exercises, rows);
      batch.insertAllOnConflictUpdate(_db.appMeta, [
        AppMetaCompanion.insert(key: _metaKey, value: '$seedVersion'),
      ]);
    });
  }

  ExercisesCompanion _datasetRow(Map<String, dynamic> raw, DateTime now) {
    final primary = _strings(raw['primaryMuscles']);
    return ExercisesCompanion.insert(
      id: raw['id'] as String,
      source: ExerciseSource.dataset,
      name: raw['name'] as String,
      trackingType: ExerciseClassification.trackingType(
        equipment: raw['equipment'] as String?,
        force: raw['force'] as String?,
      ),
      loadClass: ExerciseClassification.loadClass(raw['mechanic'] as String?),
      muscleGroup: ExerciseClassification.muscleGroup(
        primary.isEmpty ? null : primary.first,
      ),
      primaryMuscles: primary,
      secondaryMuscles: _strings(raw['secondaryMuscles']),
      equipment: Value(raw['equipment'] as String?),
      mechanic: Value(raw['mechanic'] as String?),
      level: Value(raw['level'] as String?),
      category: Value(raw['category'] as String?),
      instructions: _strings(raw['instructions']),
      images: _strings(raw['images']),
      updatedAt: now,
      synced: const Value(true),
    );
  }

  ExercisesCompanion _calisthenicsRow(Map<String, dynamic> raw, DateTime now) {
    final primary = _strings(raw['primaryMuscles']);
    return ExercisesCompanion.insert(
      id: raw['id'] as String,
      source: ExerciseSource.calisthenics,
      name: raw['name'] as String,
      trackingType: TrackingType.values.byName(raw['trackingType'] as String),
      loadClass: ExerciseClassification.loadClass(raw['mechanic'] as String?),
      muscleGroup: ExerciseClassification.muscleGroup(
        primary.isEmpty ? null : primary.first,
      ),
      primaryMuscles: primary,
      secondaryMuscles: _strings(raw['secondaryMuscles']),
      equipment: Value(raw['equipment'] as String?),
      mechanic: Value(raw['mechanic'] as String?),
      instructions: _strings(raw['instructions']),
      images: const [],
      chain: Value(raw['chain'] as String?),
      chainStep: Value(raw['step'] as int?),
      updatedAt: now,
      synced: const Value(true),
    );
  }

  static List<String> _strings(Object? value) =>
      (value as List?)?.cast<String>() ?? const [];
}
