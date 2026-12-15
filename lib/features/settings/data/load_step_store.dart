import 'dart:convert';

import '../../../core/db/app_database.dart';
import '../../workout/domain/set_rules.dart';

/// The gym's weight steps (Settings › Weight steps) in `app_meta`. Carried
/// in backups, since a new phone is usually the same gym.
class LoadStepStore {
  LoadStepStore(this._db);

  final AppDatabase _db;

  static const key = 'load_steps';

  Stream<LoadSteps> watch() =>
      (_db.select(_db.appMeta)..where((m) => m.key.equals(key)))
          .watchSingleOrNull()
          .map((row) => _parse(row?.value));

  Future<LoadSteps> load() async => _parse(
    (await (_db.select(
      _db.appMeta,
    )..where((m) => m.key.equals(key))).getSingleOrNull())?.value,
  );

  Future<void> save(LoadSteps steps) => _db
      .into(_db.appMeta)
      .insertOnConflictUpdate(
        AppMetaData(key: key, value: jsonEncode(steps.toJson())),
      );

  static LoadSteps _parse(String? raw) {
    if (raw == null) return const LoadSteps();
    try {
      final json = jsonDecode(raw);
      return json is Map<String, Object?>
          ? LoadSteps.fromJson(json)
          : const LoadSteps();
    } on FormatException {
      return const LoadSteps();
    }
  }
}
