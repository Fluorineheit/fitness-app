import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/core/db/database_provider.dart';
import 'package:gym_tracker/core/platform/platform_providers.dart';
import 'package:gym_tracker/core/platform/platform_services.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/workout/domain/rest_rules.dart';
import 'package:gym_tracker/features/workout/providers.dart';
import 'package:gym_tracker/features/workout/rest_controller.dart';

/// Records what the rest timer asked the phone to show.
class FakeRestAlert implements RestAlert {
  final shown = <DateTime>[];
  int cancels = 0;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> show({
    required DateTime endsAt,
    required String title,
    required String body,
  }) async => shown.add(endsAt);

  @override
  Future<void> cancel() async => cancels++;
}

void main() {
  late AppDatabase db;
  late DateTime now;
  late FakeRestAlert alert;
  late String setId;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  ProviderContainer container({DateTime Function()? clock}) {
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(clock ?? () => now),
        restAlertProvider.overrideWithValue(alert),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<int?> restOf(ProviderContainer c) async =>
      (await c
              .read(workoutRepositoryProvider)
              .loadWorkout((await db.select(db.workouts).getSingle()).id))!
          .exercises
          .single
          .sets
          .firstWhere((s) => s.id == setId)
          .restSeconds;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 1, 18);
    alert = FakeRestAlert();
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
            updatedAt: now,
          ),
        );
    final repo = container().read(workoutRepositoryProvider);
    final w = await repo.start();
    await repo.addExercise(w, 'bench');
    setId = (await repo.loadWorkout(w))!.exercises.single.sets.first.id;
    await repo.completeSet(setId);
  });

  tearDown(() => db.close());

  Future<RestController> started(ProviderContainer c) async {
    final rest = c.read(restControllerProvider.notifier);
    await rest.restored;
    await rest.start(
      setId: setId,
      length: const Duration(minutes: 3),
      title: 'Resting',
      body: 'Next',
    );
    return rest;
  }

  test('start shows the countdown ending at start + length', () async {
    final c = container();
    await started(c);
    expect(
      c.read(restControllerProvider)?.endsAt,
      now.add(const Duration(minutes: 3)),
    );
    expect(alert.shown, [now.add(const Duration(minutes: 3))]);
  });

  test('+30 moves the end and updates the alert', () async {
    final c = container();
    final rest = await started(c);
    await rest.shift(RestRules.step);
    expect(alert.shown.last, now.add(const Duration(seconds: 210)));
  });

  test('skip records the time actually rested and clears the alert', () async {
    final c = container();
    final rest = await started(c);
    now = now.add(const Duration(seconds: 75));
    await rest.skip();
    expect(c.read(restControllerProvider), isNull);
    expect(alert.cancels, 1);
    expect(await restOf(c), 75);
  });

  test('−30 past the end ends the rest', () async {
    final c = container();
    final rest = await started(c);
    now = now.add(const Duration(seconds: 170));
    await rest.shift(-RestRules.step);
    expect(c.read(restControllerProvider), isNull);
    expect(await restOf(c), 170);
  });

  test('a rest survives the app closing', () async {
    await started(container());
    now = now.add(const Duration(minutes: 1));

    final reopened = container();
    reopened.read(restControllerProvider);
    await reopened.read(restControllerProvider.notifier).restored;
    expect(
      reopened.read(restControllerProvider)?.remaining(now),
      const Duration(minutes: 2),
    );
  });

  test('a rest that ran out while closed is recorded in full', () async {
    await started(container());
    now = now.add(const Duration(minutes: 10));

    final reopened = container();
    reopened.read(restControllerProvider);
    await reopened.read(restControllerProvider.notifier).restored;
    expect(reopened.read(restControllerProvider), isNull);
    expect(await restOf(reopened), 180);
  });

  for (final (state, cancels) in [
    (AppLifecycleState.resumed, 1),
    (AppLifecycleState.paused, 0),
  ]) {
    test(
      'running out (app ${state.name}) records the full length; '
      '${cancels == 1 ? 'the alert is dismissed' : 'the alert stays'}',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized()
            .handleAppLifecycleStateChanged(state);
        final c = container(clock: () => DateTime.now().toUtc());
        final rest = c.read(restControllerProvider.notifier);
        await rest.restored;
        await rest.start(
          setId: setId,
          length: const Duration(milliseconds: 1500),
          title: 'Resting',
          body: 'Next',
        );
        await Future<void>.delayed(const Duration(milliseconds: 2000));
        expect(c.read(restControllerProvider), isNull);
        expect(alert.cancels, cancels);
        expect(await restOf(c), 2, reason: '1.5 s rounds to 2');
      },
    );
  }
  test('cancel drops the rest without recording it', () async {
    final c = container();
    final rest = await started(c);
    await rest.cancel();
    expect(c.read(restControllerProvider), isNull);
    expect(await restOf(c), isNull);
  });
}
