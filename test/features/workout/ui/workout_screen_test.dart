import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/core/theme/app_theme.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/workout/data/workout_repository.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';
import 'package:gym_tracker/core/platform/platform_providers.dart';
import 'package:gym_tracker/features/workout/data/rest_store.dart';
import 'package:gym_tracker/features/workout/domain/rest_rules.dart';
import 'package:gym_tracker/features/workout/providers.dart';
import 'package:gym_tracker/features/workout/rest_controller.dart';
import 'package:gym_tracker/features/workout/ui/workout_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Renders the workout screen at the phone size (412 × 760) with every
/// tracking type, so layout overflows fail the test.
void main() {
  final t = DateTime.utc(2026, 12, 1, 18);

  WorkoutExerciseView item(
    String name,
    TrackingType type,
    List<(SetKind, SetValues, bool)> sets, {
    List<SetValues> last = const [],
  }) {
    WorkoutSet row((SetKind, SetValues, bool) s, int i, String prefix) =>
        WorkoutSet(
          id: '$prefix$name$i',
          workoutExerciseId: name,
          position: i,
          kind: s.$1,
          weightKg: s.$2.weightKg,
          reps: s.$2.reps,
          seconds: s.$2.seconds,
          completedAt: s.$3 ? t : null,
          updatedAt: t,
          synced: false,
        );
    return WorkoutExerciseView(
      entry: WorkoutExercise(
        id: name,
        workoutId: 'w',
        exerciseId: name,
        position: 0,
        updatedAt: t,
        synced: false,
      ),
      exercise: Exercise(
        id: name,
        source: ExerciseSource.dataset,
        name: name,
        trackingType: type,
        loadClass: LoadClass.heavy,
        muscleGroup: MuscleGroup.other,
        primaryMuscles: const [],
        secondaryMuscles: const [],
        instructions: const [],
        images: const [],
        updatedAt: t,
        synced: true,
      ),
      sets: [for (final (i, s) in sets.indexed) row(s, i, 's')],
      lastSets: [
        for (final (i, v) in last.indexed)
          row((SetKind.working, v, true), i, 'l'),
      ],
    );
  }

  const w = SetKind.working;
  final view = WorkoutView(
    workout: Workout(id: 'w', startedAt: t, updatedAt: t, synced: false),
    exercises: [
      item(
        'Barbell Bench Press - Medium Grip',
        TrackingType.weightReps,
        [
          (SetKind.warmup, const SetValues(weightKg: 20, reps: 10), true),
          (w, const SetValues(weightKg: 62.5, reps: 8), true),
          (w, const SetValues(weightKg: 62.5, reps: 8), false),
          (w, const SetValues(weightKg: 62.5, reps: 8), false),
        ],
        last: const [
          SetValues(weightKg: 60, reps: 8),
          SetValues(weightKg: 60, reps: 8),
          SetValues(weightKg: 60, reps: 7),
        ],
      ),
      item('Assisted pull-up', TrackingType.bodyweightReps, [
        (w, const SetValues(weightKg: -20, reps: 6), false),
      ]),
      item('Tuck L-sit', TrackingType.hold, [
        (w, const SetValues(seconds: 30), false),
      ]),
    ],
  );

  testWidgets('workout screen fits a phone and shows hints', (tester) async {
    tester.view.physicalSize = const Size(412, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutProvider('w').overrideWith((ref) => Stream.value(view)),
          // Never queried here; taps would write to this empty database.
          workoutRepositoryProvider.overrideWithValue(WorkoutRepository(db)),
          restStoreProvider.overrideWithValue(RestStore(db)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const WorkoutScreen(workoutId: 'w'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Last: 60 kg × 8, 8, 7'), findsOneWidget);
    expect(find.text('Last time: 60 kg × 8'), findsOneWidget);
    expect(find.text('62.5'), findsOneWidget);
    expect(find.text('Done'), findsWidgets);
    expect(find.text('Finish workout'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('seconds'), 300);
    expect(find.text('20'), findsOneWidget);
    expect(find.text('kg assisted'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Stop the elapsed-time ticker before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a running rest shows the rest bar and the rest screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final doneSet = view.exercises.first.sets[1];
    final rest = RestPeriod.start(doneSet.id, t, const Duration(minutes: 3));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutProvider('w').overrideWith((ref) => Stream.value(view)),
          workoutRepositoryProvider.overrideWithValue(WorkoutRepository(db)),
          restControllerProvider.overrideWith(() => _FixedRest(rest)),
          clockProvider.overrideWithValue(
            () => t.add(const Duration(minutes: 1)),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const WorkoutScreen(workoutId: 'w'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Rest 2:00'), findsOneWidget);

    await tester.tap(find.text('Rest 2:00'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2:00'), findsOneWidget);
    expect(find.text('of 3:00'), findsOneWidget);
    expect(
      find.text('Barbell Bench Press - Medium Grip · set 2 · 62.5 kg × 8'),
      findsOneWidget,
    );
    expect(find.text('Skip rest'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('exercise cards collapse to a summary and expand again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutProvider('w').overrideWith((ref) => Stream.value(view)),
          workoutRepositoryProvider.overrideWithValue(WorkoutRepository(db)),
          restStoreProvider.overrideWithValue(RestStore(db)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const WorkoutScreen(workoutId: 'w'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    const bench = 'Barbell Bench Press - Medium Grip';
    const summary = '2 of 4 sets done · 62.5 kg × 8';
    expect(find.text('62.5'), findsOneWidget, reason: 'bench stepper shown');

    await tester.tap(find.text(bench));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(summary), findsOneWidget);
    expect(find.text('62.5'), findsNothing);
    expect(find.text('Last: 60 kg × 8, 8, 7'), findsNothing);

    await tester.tap(find.text(bench));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(summary), findsNothing);
    expect(find.text('62.5'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(PopupMenuButton<void>),
      ),
    );
    // Let the menu finish opening; taps are ignored while it animates.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('Collapse all'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Done'), findsNothing, reason: 'every card collapsed');
    expect(find.text('0 of 1 sets done'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Done starts the rest even though its card is replaced', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    // After Done, bench set 2 is done and set 3 becomes the current set, so
    // the widget whose Done was pressed is removed (the bug seen on phone).
    final bench = view.exercises.first;
    final pressed = bench.sets[2];
    final after = WorkoutView(
      workout: view.workout,
      exercises: [
        WorkoutExerciseView(
          entry: bench.entry,
          exercise: bench.exercise,
          lastSets: bench.lastSets,
          sets: [
            for (final s in bench.sets)
              s.id == pressed.id ? s.copyWith(completedAt: Value(t)) : s,
          ],
        ),
        ...view.exercises.skip(1),
      ],
    );
    final views = StreamController<WorkoutView?>()..add(view);
    addTearDown(views.close);
    final repo = _FakeRepo(db, views, after);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workoutProvider('w').overrideWith((ref) => views.stream),
          workoutRepositoryProvider.overrideWithValue(repo),
          restStoreProvider.overrideWithValue(_MemoryRestStore(db)),
          clockProvider.overrideWithValue(() => t),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const WorkoutScreen(workoutId: 'w'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Done').first);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(repo.completed, [pressed.id]);
    expect(tester.takeException(), isNull);
    expect(find.text('Skip rest'), findsOneWidget, reason: 'rest screen open');
    expect(find.text('3:00'), findsOneWidget, reason: 'heavy lift: 3 min');

    await tester.pumpWidget(const SizedBox());
  });
}

/// Completes sets in memory and publishes the next view, like the database
/// stream would.
class _FakeRepo extends WorkoutRepository {
  _FakeRepo(super.db, this.views, this.after);

  final StreamController<WorkoutView?> views;
  final WorkoutView after;
  final completed = <String>[];

  @override
  Future<void> completeSet(String setId) async {
    completed.add(setId);
    views.add(after);
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<WorkoutView?> loadWorkout(String id) async => after;
}

/// Keeps nothing, so no database I/O runs under the widget-test clock.
class _MemoryRestStore extends RestStore {
  _MemoryRestStore(super.db);

  @override
  Future<StoredRest?> load() async => null;

  @override
  Future<void> save(StoredRest rest) async {}

  @override
  Future<void> clear() async {}
}

/// A rest that is already running, without timers or storage.
class _FixedRest extends RestController {
  _FixedRest(this.period);

  final RestPeriod period;

  @override
  RestPeriod? build() {
    restored = Future.value();
    return period;
  }
}
