import 'dart:convert';

import '../../../core/db/app_database.dart';
import '../domain/reminder_rules.dart';

/// Reminder days and time in `app_meta`. Device-local: never synced.
class ReminderStore {
  ReminderStore(this._db);

  final AppDatabase _db;

  static const _key = 'reminders';

  Stream<ReminderSettings> watch() =>
      (_db.select(_db.appMeta)..where((m) => m.key.equals(_key)))
          .watchSingleOrNull()
          .map((row) => _parse(row?.value));

  Future<ReminderSettings> load() async => _parse(
    (await (_db.select(
      _db.appMeta,
    )..where((m) => m.key.equals(_key))).getSingleOrNull())?.value,
  );

  Future<void> save(ReminderSettings settings) => _db
      .into(_db.appMeta)
      .insertOnConflictUpdate(
        AppMetaData(key: _key, value: jsonEncode(settings.toJson())),
      );

  static ReminderSettings _parse(String? raw) {
    if (raw == null) return const ReminderSettings();
    try {
      final json = jsonDecode(raw);
      return json is Map<String, Object?>
          ? ReminderSettings.fromJson(json)
          : const ReminderSettings();
    } on FormatException {
      return const ReminderSettings();
    }
  }
}
