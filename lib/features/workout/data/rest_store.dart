import 'dart:convert';

import '../../../core/db/app_database.dart';
import '../domain/rest_rules.dart';

/// A running rest, with the text its notification shows.
typedef StoredRest = ({RestPeriod period, String title, String body});

/// Keeps the running rest (and the one-time setup flag) in `app_meta`, so a
/// rest survives the app being closed. Device-local: never synced.
class RestStore {
  RestStore(this._db);

  final AppDatabase _db;

  static const _restKey = 'rest_period';
  static const _setupKey = 'rest_setup_done';

  Future<StoredRest?> load() async {
    final raw = await _get(_restKey);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, Object?>;
      final period = RestPeriod.fromJson(json);
      if (period == null) return null;
      return (
        period: period,
        title: '${json['title'] ?? 'Resting'}',
        body: '${json['body'] ?? ''}',
      );
    } on FormatException {
      return null;
    }
  }

  Future<void> save(StoredRest rest) => _put(
    _restKey,
    jsonEncode({
      ...rest.period.toJson(),
      'title': rest.title,
      'body': rest.body,
    }),
  );

  Future<void> clear() =>
      (_db.delete(_db.appMeta)..where((m) => m.key.equals(_restKey))).go();

  Future<bool> isSetupDone() async => await _get(_setupKey) != null;

  Future<void> markSetupDone() => _put(_setupKey, 'true');

  Future<String?> _get(String key) async => (await (_db.select(
    _db.appMeta,
  )..where((m) => m.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _put(String key, String value) => _db
      .into(_db.appMeta)
      .insertOnConflictUpdate(AppMetaData(key: key, value: value));
}
