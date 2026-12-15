import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/readiness/data/bodyweight_repository.dart';
import 'package:gym_tracker/features/readiness/domain/readiness.dart';
import 'package:gym_tracker/features/workout/data/workout_repository.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('Readiness', () {
    test('summary lists only what was answered', () {
      expect(
        const Readiness(sleepHours: 7.5, sleepQuality: 4, energy: 3).summary,
        'Slept 7.5 h · sleep 4/5 · energy 3/5',
      );
      expect(const Readiness(sleepHours: 8).summary, 'Slept 8 h');
      expect(const Readiness().isEmpty, isTrue);
    });

    test('sleep steps by half an hour within 0–14 h', () {
      expect(const Readiness().stepSleep(0.5).sleepHours, 8);
      expect(const Readiness(sleepHours: 0).stepSleep(-0.5).sleepHours, 0);
      expect(const Readiness(sleepHours: 14).stepSleep(0.5).sleepHours, 14);
    });

    test('answers can be cleared', () {
      const r = Readiness(sleepHours: 7, sleepQuality: 4, energy: 2);
      expect(
        r.copyWith(sleepQuality: () => null),
        const Readiness(sleepHours: 7, energy: 2),
      );
    });
  });

  group('BodyweightRules', () {
    test('clamp keeps one decimal within 20–300 kg', () {
      expect(BodyweightRules.clamp(72.449), 72.4);
      expect(BodyweightRules.clamp(5), 20);
      expect(BodyweightRules.clamp(500), 300);
    });

    test('day round trip', () {
      final day = BodyweightRules.day(DateTime(2026, 3, 5, 23, 59));
      expect(day, '2026-03-05');
      expect(BodyweightRules.parseDay(day), DateTime(2026, 3, 5));
    });

    for (final (kg, text) in [
      (0.4, '+0.4 kg'),
      (-1.2, '−1.2 kg'),
      (0.04, '±0 kg'),
      (2.0, '+2 kg'),
    ]) {
      test(
        'change $kg → $text',
        () => expect(BodyweightRules.change(kg), text),
      );
    }
  });

  group('repositories', () {
    late AppDatabase db;
    late DateTime now;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      now = DateTime(2026, 12, 15, 8);
    });
    tearDown(() => db.close());

    test(
      'bodyweight: one reading per day, newest first, soft delete',
      () async {
        final repo = BodyweightRepository(db, clock: () => now);
        await repo.log(72.4);
        await repo.log(72.1); // the same day again
        now = DateTime(2026, 12, 16, 7);
        await repo.log(71.9);
        await repo.log(73, day: '2026-12-10');

        var all = await repo.watchAll().first;
        expect(
          [for (final b in all) (b.day, b.kg)],
          [('2026-12-16', 71.9), ('2026-12-15', 72.1), ('2026-12-10', 73.0)],
        );

        await repo.delete(all.first.id);
        all = await repo.watchAll().first;
        expect(all.first.day, '2026-12-15');
        expect(
          (await db.select(db.bodyweights).get()).length,
          3,
          reason: 'kept as a soft delete',
        );
      },
    );

    test('readiness is saved on the workout; the last one is found', () async {
      var t = DateTime.utc(2026, 12, 15, 8);
      final repo = WorkoutRepository(
        db,
        clock: () => t = t.add(const Duration(minutes: 1)),
      );
      final a = await repo.start();
      const r = Readiness(sleepHours: 6.5, sleepQuality: 3, energy: 4);
      await repo.setReadiness(a, r);
      expect((await repo.loadWorkout(a))!.workout.readiness, r);
      expect(await repo.lastReadiness(except: a), isNull);

      await repo.finish(a);
      final b = await repo.start();
      expect(await repo.lastReadiness(except: b), r);

      await repo.setReadiness(a, const Readiness());
      expect(await repo.lastReadiness(), isNull, reason: 'removed');
    });
  });
}
