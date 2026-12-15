import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/db/app_database.dart';
import '../domain/readiness.dart';

/// The bodyweight log: one reading per local day; logging a day again
/// replaces its reading. Removals are soft deletes.
class BodyweightRepository {
  BodyweightRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;
  static const _uuid = Uuid();

  /// Newest day first.
  Stream<List<Bodyweight>> watchAll() =>
      (_db.select(_db.bodyweights)
            ..where((b) => b.deletedAt.isNull())
            ..orderBy([(b) => OrderingTerm.desc(b.day)]))
          .watch();

  /// Saves [kg] for [day] (default today), replacing that day's reading.
  Future<void> log(double kg, {String? day}) => _db.transaction(() async {
    final date = day ?? BodyweightRules.day(_clock());
    final now = _clock().toUtc();
    final value = BodyweightRules.clamp(kg);
    final existing =
        await (_db.select(_db.bodyweights)
              ..where((b) => b.day.equals(date) & b.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    if (existing != null) {
      await (_db.update(
        _db.bodyweights,
      )..where((b) => b.id.equals(existing.id))).write(
        BodyweightsCompanion(
          kg: Value(value),
          updatedAt: Value(now),
          synced: const Value(false),
        ),
      );
      return;
    }
    await _db
        .into(_db.bodyweights)
        .insert(
          BodyweightsCompanion.insert(
            id: _uuid.v4(),
            day: date,
            kg: value,
            updatedAt: now,
          ),
        );
  });

  Future<void> delete(String id) =>
      (_db.update(_db.bodyweights)..where((b) => b.id.equals(id))).write(
        BodyweightsCompanion(
          deletedAt: Value(_clock().toUtc()),
          updatedAt: Value(_clock().toUtc()),
          synced: const Value(false),
        ),
      );
}
