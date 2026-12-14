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
