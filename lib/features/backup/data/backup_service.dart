import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/db/app_database.dart';

/// What a backup file holds, for the import confirmation.
class BackupSummary {
  const BackupSummary({
    required this.exportedAt,
    required this.workouts,
    required this.routines,
    required this.customExercises,
  });

  final DateTime? exportedAt;
  final int workouts;
  final int routines;
  final int customExercises;
}

class ImportResult {
  const ImportResult({required this.added, required this.updated});

  final int added;
  final int updated;
}

/// The file cannot be imported; [message] says why, in plain words.
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A manual backup of everything the user made (DESIGN.md › Data model):
/// custom exercises, notes, workouts with their sets, routines, and the
/// rotation, reminder and weight step settings. Rows are kept exactly as stored,
/// soft-deleted ones included, so nothing is lost or reinterpreted.
///
/// Import merges by id and never deletes: a row missing here is added, a row
/// here is replaced only when the file's copy is newer (`updated_at`).
class BackupService {
  BackupService(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  static const app = 'repforge';
  static const format = 1;

  /// Settings worth carrying to a new phone; added only if missing here.
  static const metaKeys = ['rotation_next', 'reminders', 'load_steps'];

  /// In foreign-key order, so parents are imported before children.
  List<({TableInfo table, String key, String? where})> get _tables => [
    (table: _db.exercises, key: 'id', where: "source = 'custom'"),
    (table: _db.exerciseNotes, key: 'exercise_id', where: null),
    (table: _db.routines, key: 'id', where: null),
    (table: _db.routineExercises, key: 'id', where: null),
    (table: _db.workouts, key: 'id', where: null),
    (table: _db.workoutExercises, key: 'id', where: null),
    (table: _db.workoutSets, key: 'id', where: null),
    (table: _db.bodyweights, key: 'id', where: null),
  ];

  /// The whole backup as pretty-printed JSON.
  Future<String> exportJson() async {
    final tables = <String, List<Map<String, Object?>>>{};
    for (final t in _tables) {
      final name = t.table.actualTableName;
      final rows = await _db
          .customSelect(
            'SELECT * FROM $name${t.where == null ? '' : ' WHERE ${t.where}'}',
            readsFrom: {t.table},
          )
          .get();
      tables[name] = [for (final r in rows) r.data];
    }
    final meta = await (_db.select(
      _db.appMeta,
    )..where((m) => m.key.isIn(metaKeys))).get();

    return const JsonEncoder.withIndent(' ').convert({
      'app': app,
      'format': format,
      'schemaVersion': _db.schemaVersion,
      'exportedAt': _clock().toUtc().toIso8601String(),
      'tables': tables,
      'meta': {for (final m in meta) m.key: m.value},
    });
  }

  /// "repforge-backup-2026-12-14.json".
  String fileName() {
    final d = _clock();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'repforge-backup-${d.year}-${two(d.month)}-${two(d.day)}.json';
  }

  /// Checks the file and counts what is in it. Throws [BackupException].
  BackupSummary read(String json) {
    final file = _decode(json);
    final tables = file['tables'] as Map<String, Object?>;
    int count(String table, [bool Function(Map<String, Object?>)? test]) => [
      for (final r in (tables[table] as List?) ?? const [])
        if (r is Map<String, Object?> &&
            r['deleted_at'] == null &&
            (test == null || test(r)))
          r,
    ].length;
    return BackupSummary(
      exportedAt: DateTime.tryParse('${file['exportedAt']}'),
      workouts: count('workouts', (r) => r['finished_at'] != null),
      routines: count('routines'),
      customExercises: count('exercises'),
    );
  }

  /// Merges the file into this database in one transaction: all or
  /// nothing. Throws [BackupException].
  Future<ImportResult> import(String json) async {
    final file = _decode(json);
    final tables = file['tables'] as Map<String, Object?>;
    var added = 0;
    var updated = 0;
    try {
      await _db.transaction(() async {
        for (final t in _tables) {
          final name = t.table.actualTableName;
          for (final row in (tables[name] as List?) ?? const []) {
            if (row is! Map<String, Object?>) {
              throw const BackupException('This backup file is damaged.');
            }
            final existing = await _db
                .customSelect(
                  'SELECT updated_at FROM $name WHERE ${t.key} = ?',
                  variables: [Variable(row[t.key])],
                )
                .getSingleOrNull();
            if (existing == null) {
              added++;
            } else if (_newer(row['updated_at'], existing.data['updated_at'])) {
              updated++;
            } else {
              continue;
            }
            await _db
                .into(t.table)
                .insertOnConflictUpdate(t.table.map(row) as Insertable);
          }
        }
        final meta = file['meta'];
        if (meta is Map<String, Object?>) {
          for (final key in metaKeys) {
            final value = meta[key];
            if (value is! String) continue;
            await _db
                .into(_db.appMeta)
                .insert(
                  AppMetaData(key: key, value: value),
                  mode: InsertMode.insertOrIgnore,
                );
          }
        }
      });
    } on BackupException {
      rethrow;
    } on Object {
      // A row that does not fit the tables, or points at an exercise this
      // app does not have: nothing was changed.
      throw const BackupException(
        'This backup could not be imported. Nothing was changed.',
      );
    }
    return ImportResult(added: added, updated: updated);
  }

  Map<String, Object?> _decode(String json) {
    final Object? file;
    try {
      file = jsonDecode(json);
    } on FormatException {
      throw const BackupException('This is not a Repforge backup file.');
    }
    if (file is! Map<String, Object?> ||
        file['app'] != app ||
        file['tables'] is! Map<String, Object?>) {
      throw const BackupException('This is not a Repforge backup file.');
    }
    final version = file['schemaVersion'];
    if (file['format'] != format ||
        version is! int ||
        version > _db.schemaVersion) {
      throw const BackupException(
        'This backup was made by a newer version of Repforge. '
        'Update the app, then import it.',
      );
    }
    return file;
  }

  static bool _newer(Object? file, Object? here) {
    final a = DateTime.tryParse('$file');
    final b = DateTime.tryParse('$here');
    return a != null && (b == null || a.isAfter(b));
  }
}
