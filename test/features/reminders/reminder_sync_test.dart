import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/core/db/database_provider.dart';
import 'package:gym_tracker/core/platform/platform_providers.dart';
import 'package:gym_tracker/core/platform/platform_services.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/reminders/domain/reminder_rules.dart';
import 'package:gym_tracker/features/reminders/providers.dart';
import 'package:gym_tracker/features/routines/data/routine_repository.dart';
import 'package:gym_tracker/features/workout/data/workout_repository.dart';

/// Records what would be scheduled on the phone.
class FakeReminders implements TrainingReminders {
  List<DateTime> times = const [];
  String body = '';
  int calls = 0;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> replaceAll(
    List<DateTime> times, {
    required String title,
    required String body,
  }) async {
    calls++;
    this.times = times;
    this.body = body;
  }

  @override
  Future<void> showNow({required String title, required String body}) async {}
}

void main() {
  late AppDatabase db;
  late FakeReminders reminders;
  late ProviderContainer c;
  // Monday 14 Dec 2026, 9:00 local.
  final now = DateTime(2026, 12, 14, 9);

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    reminders = FakeReminders();
    c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now.toUtc()),
        trainingRemindersProvider.overrideWithValue(reminders),
      ],
    );
    c.listen(reminderSyncProvider, (_, _) {});
    await db
        .into(db.exercises)
        .insert(
          ExercisesCompanion.insert(
            id: 'bench',
            source: ExerciseSource.dataset,
            name: 'Bench',
            trackingType: TrackingType.weightReps,
            loadClass: LoadClass.heavy,
            muscleGroup: MuscleGroup.chest,
            primaryMuscles: const [],
            secondaryMuscles: const [],
            instructions: const [],
            images: const [],
            equipment: const Value('barbell'),
            updatedAt: now.toUtc(),
          ),
        );
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  /// Lets database streams deliver, then waits for the sync to finish.
  Future<void> settled() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await c.read(reminderSyncProvider.future);
    }
  }

  const mwf = ReminderSettings(
    days: {DateTime.monday, DateTime.wednesday, DateTime.friday},
  );

  test('off: nothing scheduled', () async {
    await settled();
    expect(reminders.calls, greaterThan(0));
    expect(reminders.times, isEmpty);
  });

  test('settings saved are scheduled, naming the next routine', () async {
    final routines = RoutineRepository(db);
    await routines.create('Push A');
    await routines.create('Pull A');
    await c.read(reminderStoreProvider).save(mwf);
    await settled();

    expect(reminders.times.first, DateTime(2026, 12, 14, 18));
    expect(reminders.times, hasLength(12));
    expect(reminders.body, 'Next up: Push A');

    await routines.skip();
    await settled();
    expect(reminders.body, 'Next up: Pull A');
  });

  test('training today drops today\'s reminder', () async {
    await c.read(reminderStoreProvider).save(mwf);
    await settled();
    expect(reminders.times.first, DateTime(2026, 12, 14, 18));

    final workouts = WorkoutRepository(db, clock: () => now.toUtc());
    final w = await workouts.start();
    await settled();
    expect(
      reminders.times.first,
      DateTime(2026, 12, 16, 18),
      reason: 'a workout is in progress',
    );

    await workouts.addExercise(w, 'bench');
    final set = (await workouts.loadWorkout(w))!.exercises.single.sets.first;
    await workouts.completeSet(set.id);
    await workouts.finish(w);
    await settled();
    expect(
      reminders.times.first,
      DateTime(2026, 12, 16, 18),
      reason: 'finished one today',
    );
  });

  test('settings survive a reload', () async {
    final store = c.read(reminderStoreProvider);
    await store.save(mwf.copyWith(hour: 6, minute: 30));
    expect(await store.load(), mwf.copyWith(hour: 6, minute: 30));
  });
}
